"use strict";
/**
 * Enhanced Lyrics Service - Additional sources and improvements
 *
 * This service adds:
 * - Musixmatch API integration
 * - Lyrics caching
 * - Better error handling
 * - Quality scoring
 */
var __createBinding = (this && this.__createBinding) || (Object.create ? (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    var desc = Object.getOwnPropertyDescriptor(m, k);
    if (!desc || ("get" in desc ? !m.__esModule : desc.writable || desc.configurable)) {
      desc = { enumerable: true, get: function() { return m[k]; } };
    }
    Object.defineProperty(o, k2, desc);
}) : (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    o[k2] = m[k];
}));
var __setModuleDefault = (this && this.__setModuleDefault) || (Object.create ? (function(o, v) {
    Object.defineProperty(o, "default", { enumerable: true, value: v });
}) : function(o, v) {
    o["default"] = v;
});
var __importStar = (this && this.__importStar) || (function () {
    var ownKeys = function(o) {
        ownKeys = Object.getOwnPropertyNames || function (o) {
            var ar = [];
            for (var k in o) if (Object.prototype.hasOwnProperty.call(o, k)) ar[ar.length] = k;
            return ar;
        };
        return ownKeys(o);
    };
    return function (mod) {
        if (mod && mod.__esModule) return mod;
        var result = {};
        if (mod != null) for (var k = ownKeys(mod), i = 0; i < k.length; i++) if (k[i] !== "default") __createBinding(result, mod, k[i]);
        __setModuleDefault(result, mod);
        return result;
    };
})();
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.LyricsEnhancementService = void 0;
const axios_1 = __importDefault(require("axios"));
const system_settings_service_1 = require("./system-settings.service");
class LyricsEnhancementService {
    static lyricsCache = new Map();
    static CACHE_TTL = 1000 * 60 * 60 * 24 * 7; // 7 days
    /**
     * Aggressively scrubs unwanted text like "Lyrics for X", "Submit Corrections", etc.
     */
    /**
     * Strictly verifies whether a text represents genuine song lyrics vs movie credits, video descriptions, or artist rosters.
     */
    static isValidSongLyrics(text) {
        if (!text || typeof text !== 'string')
            return false;
        const clean = text.trim();
        if (clean.length < 30)
            return false;
        const lines = clean.split('\n').map(l => l.trim()).filter(l => l.length > 0);
        if (lines.length < 4)
            return false;
        // Keywords indicative of descriptions, video credits, or streaming links
        const garbageKeywordsRegex = /\b(directed by|music by|sung by|singers?|starring|cast|lyricist|choreograph(er|y)|dop|cinematograph(er|y)|editor|producer|production|co-producer|executive producer|banner|music label|audio label|audio on|streaming on|stream on|stream now|listen on|download on|available on|subscribe|subscribers|official video|lyric video|official audio|all rights reserved|copyright|recorded at|mixed by|mastered by|guitars?|bass|percussion|flute|sound engineer|pro:|pr:|release date|label:|movie:|film:)\b/i;
        let garbageLinesCount = 0;
        let colonKeyValueLines = 0;
        for (const line of lines) {
            if (line.startsWith('http://') || line.startsWith('https://')) {
                garbageLinesCount++;
                continue;
            }
            if (garbageKeywordsRegex.test(line)) {
                garbageLinesCount++;
            }
            // Lines like "Role: Name" or "Credit: Value"
            if (/^[A-Za-z\s]{3,20}\s*:\s*[A-Za-z0-9\s,.-]{2,}$/.test(line)) {
                colonKeyValueLines++;
            }
        }
        // If more than 20% of lines are credit garbage or more than 35% are key-value lines, reject
        if (garbageLinesCount / lines.length > 0.20) {
            console.log(`[LyricsValidator] Rejected lyrics candidate: ${garbageLinesCount}/${lines.length} lines contain video credits/description keywords.`);
            return false;
        }
        if (colonKeyValueLines / lines.length > 0.35) {
            console.log(`[LyricsValidator] Rejected lyrics candidate: ${colonKeyValueLines}/${lines.length} lines are key-value credit pairs.`);
            return false;
        }
        return true;
    }
    /**
     * Aggressively scrubs unwanted text like "Lyrics for X", "Submit Corrections", description headers, etc.
     */
    static cleanLyricsText(lyrics) {
        if (!lyrics)
            return '';
        let clean = lyrics;
        clean = clean.replace(/Submit Corrections.*/gis, '');
        clean = clean.replace(/\*{7}.*?\*{7}/gs, '');
        clean = clean.replace(/^.*Lyrics for.*?by.*?\n+/i, '');
        clean = clean.replace(/^.*Paroles de la chanson.*?\n+/i, '');
        clean = clean.replace(/Writer\(s\):.*/gis, '');
        clean = clean.replace(/<!-- Usage of azlyrics.*?-->/gis, '');
        clean = clean.replace(/\d*Embed$/i, '');
        clean = clean.replace(/You might also like/gi, '');
        // Remove video description footer links & social calls
        const lines = clean.split('\n');
        const filteredLines = lines.filter(l => {
            const line = l.trim().toLowerCase();
            if (line.startsWith('http://') || line.startsWith('https://'))
                return false;
            if (line.startsWith('follow us on') || line.startsWith('subscribe to') || line.startsWith('stream full song'))
                return false;
            return true;
        });
        return filteredLines.join('\n').trim();
    }
    /**
     * Fetch from lrc.red (Apple Music Word-by-word / Syllable synced lyrics)
     */
    static async fetchLrcRed(title, artist, isrc, targetLanguage) {
        try {
            console.log(`[lrc.red] Checking for word-by-word lyrics: "${title}" by ${artist}`);
            if (isrc) {
                const res = await axios_1.default.get(`https://lrc.red/s/${isrc}.lrc`, { timeout: 3000 });
                if (res.status === 200 && res.data && typeof res.data === 'string' && res.data.length > 50) {
                    if (targetLanguage && this.isLyricsLanguageMismatch(res.data, targetLanguage)) {
                        console.log(`[lrc.red] Rejecting ISRC lyrics due to language mismatch with "${targetLanguage}".`);
                    }
                    else {
                        console.log(`[lrc.red] Found word-by-word lyrics directly for ISRC: ${isrc}`);
                        return { lyrics: res.data, isSynced: true, quality: 6, source: 'lrc.red (Word-by-word)' };
                    }
                }
            }
            const cleanT = title.replace(/\(.*\)/g, '').replace(/\[.*\]/g, '').trim();
            const cleanA = artist.split(',')[0].split('&')[0].trim();
            const mbRes = await axios_1.default.get(`https://musicbrainz.org/ws/2/recording?query=recording:%22${encodeURIComponent(cleanT)}%22%20AND%20artist:%22${encodeURIComponent(cleanA)}%22&fmt=json`, { headers: { 'User-Agent': 'ZenifyApp/1.0 (contact@zenify.local)' }, timeout: 3000 });
            if (mbRes.data?.recordings && Array.isArray(mbRes.data.recordings)) {
                for (const rec of mbRes.data.recordings.slice(0, 4)) {
                    if (rec.isrcs && Array.isArray(rec.isrcs)) {
                        for (const candIsrc of rec.isrcs) {
                            try {
                                const testRes = await axios_1.default.get(`https://lrc.red/s/${candIsrc}.lrc`, { timeout: 2500 });
                                if (testRes.status === 200 && testRes.data && typeof testRes.data === 'string' && testRes.data.length > 50) {
                                    if (targetLanguage && this.isLyricsLanguageMismatch(testRes.data, targetLanguage)) {
                                        console.log(`[lrc.red] Skipping candidate ISRC ${candIsrc} - language mismatch for "${targetLanguage}".`);
                                        continue;
                                    }
                                    console.log(`[lrc.red] Found word-by-word lyrics via MusicBrainz ISRC: ${candIsrc}`);
                                    return { lyrics: testRes.data, isSynced: true, quality: 6, source: 'lrc.red (Word-by-word)' };
                                }
                            }
                            catch (e) { }
                        }
                    }
                }
            }
        }
        catch (e) { }
        return null;
    }
    /**
     * Fetch from Better Lyrics (Apple Music Word-by-word TTML & Synced Lyrics)
     * Upstream: https://github.com/better-lyrics/better-lyrics
     */
    static async fetchBetterLyrics(title, artist, durationSeconds, albumName, isrc, targetLanguage) {
        try {
            const { BetterLyricsProvider } = await Promise.resolve().then(() => __importStar(require('../lyrics/providers/better-lyrics.provider.js')));
            const provider = new BetterLyricsProvider();
            const doc = await provider.fetch({
                title,
                artist,
                album: albumName,
                duration: durationSeconds,
                isrc
            });
            if (doc && Array.isArray(doc.lines) && doc.lines.length > 0) {
                const sampleText = doc.lines.map(l => l.text).join(' ');
                if (targetLanguage && this.isLyricsLanguageMismatch(sampleText, targetLanguage)) {
                    console.log(`[BetterLyrics] Candidate rejected due to language mismatch with "${targetLanguage}".`);
                    return null;
                }
                const isWord = doc.syncLevel === 'word' || doc.syncLevel === 'ai-word';
                console.log(`[BetterLyrics] Sourced ${doc.lines.length} lines (${doc.syncLevel}) for "${title}" by ${artist}`);
                return {
                    lyrics: JSON.stringify(doc),
                    isSynced: true,
                    quality: isWord ? 6 : 5,
                    source: isWord ? 'Better Lyrics (Word-by-word)' : 'Better Lyrics (Line-synced)',
                    doc
                };
            }
        }
        catch (err) {
            console.warn('[BetterLyrics] fetch error:', err.message);
        }
        return null;
    }
    /**
     * Fetch from Unison (Community crowdsourced & composer synced lyrics)
     * Upstream: https://unison.betterlyrics.org
     */
    static async fetchUnison(title, artist, durationSeconds, isrc, videoId, targetLanguage) {
        try {
            const { UnisonProvider } = await Promise.resolve().then(() => __importStar(require('../lyrics/providers/unison.provider.js')));
            const provider = new UnisonProvider();
            const doc = await provider.fetch({
                title,
                artist,
                duration: durationSeconds,
                isrc,
                trackId: videoId
            });
            if (doc && Array.isArray(doc.lines) && doc.lines.length > 0) {
                const sampleText = doc.lines.map(l => l.text).join(' ');
                if (targetLanguage && this.isLyricsLanguageMismatch(sampleText, targetLanguage)) {
                    console.log(`[Unison] Candidate rejected due to language mismatch with "${targetLanguage}".`);
                    return null;
                }
                const isWord = doc.syncLevel === 'word' || doc.syncLevel === 'ai-word';
                console.log(`[Unison] Sourced ${doc.lines.length} lines (${doc.syncLevel}) for "${title}" by ${artist}`);
                return {
                    lyrics: JSON.stringify(doc),
                    isSynced: true,
                    quality: isWord ? 6 : 5,
                    source: isWord ? 'Unison (Word-by-word)' : 'Unison (Line-synced)',
                    doc
                };
            }
        }
        catch (err) {
            console.warn('[Unison] fetch error:', err.message);
        }
        return null;
    }
    /**
     * Checks if a candidate lyrics snippet conflicts with the expected song language.
     * Prevents cross-language dubs (e.g. Telugu lyrics for Tamil songs or vice versa),
     * supporting both native scripts and Romanized (Latin transliterated) text.
     */
    static isLyricsLanguageMismatch(lyricsText, expectedLang) {
        if (!lyricsText || !expectedLang)
            return false;
        const lang = expectedLang.toLowerCase().trim();
        if (lang === 'instrumental' || lang === 'other' || lang === 'universal')
            return false;
        // 1. Native script detection (Unicode ranges)
        const teluguChars = (lyricsText.match(/[\u0c00-\u0c7f]/g) || []).length;
        const tamilChars = (lyricsText.match(/[\u0b80-\u0bff]/g) || []).length;
        const hindiChars = (lyricsText.match(/[\u0900-\u097f]/g) || []).length;
        const malayalamChars = (lyricsText.match(/[\u0d00-\u0d7f]/g) || []).length;
        const kannadaChars = (lyricsText.match(/[\u0c80-\u0cff]/g) || []).length;
        if (lang === 'tamil') {
            if (teluguChars >= 3 && teluguChars > tamilChars)
                return true;
            if (hindiChars >= 5 && hindiChars > tamilChars)
                return true;
            if (malayalamChars >= 5 && malayalamChars > tamilChars)
                return true;
            if (kannadaChars >= 5 && kannadaChars > tamilChars)
                return true;
        }
        else if (lang === 'telugu') {
            if (tamilChars >= 3 && tamilChars > teluguChars)
                return true;
            if (hindiChars >= 5 && hindiChars > teluguChars)
                return true;
            if (malayalamChars >= 5 && malayalamChars > teluguChars)
                return true;
            if (kannadaChars >= 5 && kannadaChars > teluguChars)
                return true;
        }
        else if (lang === 'hindi') {
            if (tamilChars >= 3 || teluguChars >= 3 || malayalamChars >= 3 || kannadaChars >= 3)
                return true;
        }
        else if (lang === 'malayalam') {
            if (tamilChars >= 5 && tamilChars > malayalamChars)
                return true;
            if (teluguChars >= 3)
                return true;
        }
        else if (lang === 'kannada') {
            if (tamilChars >= 3 || teluguChars >= 5 || hindiChars >= 5)
                return true;
        }
        // 2. Romanized / Latin vocabulary detection
        // Many Indian songs are cataloged in Latin transliteration (e.g. "Kaavaalaa", "Nuvvu kaavali").
        const lower = lyricsText.toLowerCase();
        // Telugu distinctive Romanized words
        const teluguTokens = [
            'nuvvu', 'nuvve', 'nenu', 'meeru', 'chala', 'ledu', 'ledhu', 'undhi', 'undi',
            'chesi', 'cheppina', 'unnanu', 'kavali', 'raavali', 'raavayya', 'raavaiyya', 'chudu',
            'ammai', 'abbayi', 'vachave', 'vachava', 'ledhaiyya', 'chebutha', 'manasulo',
            'cheyyi', 'cheppave', 'ekkada', 'endhuku', 'chusthe', 'chusa', 'kalisi', 'pillada',
            'ippudu', 'anukunna', 'telusa', 'ippude', 'naatho', 'neetho', 'nannu', 'ninnu', 'gunde'
        ];
        // Tamil distinctive Romanized words
        const tamilTokens = [
            'machan', 'machatha', 'achatha', 'naan', 'nee', 'enakku', 'unakku', 'enna',
            'edhu', 'epdi', 'solla', 'sonna', 'kooda', 'mattum', 'thaan', 'dhaan', 'uyire',
            'podhum', 'vandhaaye', 'paathu', 'theriyum', 'illai', 'illa', 'illama', 'azhaga',
            'azhage', 'pesum', 'kadhal', 'manasu', 'nillu', 'vaada', 'vaadi', 'aachu', 'pochu',
            'vandha', 'serndha', 'paarvai', 'siricha', 'nenjukulle', 'nenjil', 'kannukulla',
            'kanna', 'kannu', 'vazha', 'therinja', 'irukku', 'irukken', 'vandhuten'
        ];
        // Hindi distinctive Romanized words
        const hindiTokens = [
            'mera', 'meri', 'mere', 'tere', 'teri', 'tera', 'hum', 'tum', 'aap', 'kya',
            'kyun', 'nahi', 'nahin', 'hoga', 'hogi', 'karna', 'karo', 'dekha', 'zindagi',
            'ishq', 'pyar', 'baat', 'kuch', 'saath', 'raha', 'rahi', 'karte', 'chahiye',
            'chal', 'bolo', 'aankhon', 'muskuraye', 'dilbar', 'duniya'
        ];
        const countTokens = (tokens) => {
            let count = 0;
            for (const token of tokens) {
                const regex = new RegExp(`\\b${token}\\b`, 'gi');
                const m = lower.match(regex);
                if (m)
                    count += m.length;
            }
            return count;
        };
        const teluguCount = countTokens(teluguTokens);
        const tamilCount = countTokens(tamilTokens);
        const hindiCount = countTokens(hindiTokens);
        if (lang === 'tamil') {
            if (teluguCount >= 3 && teluguCount > tamilCount * 1.5) {
                console.log(`[LanguageMismatch] Detected Telugu lyrics for expected Tamil song (Telugu tokens: ${teluguCount}, Tamil: ${tamilCount})`);
                return true;
            }
            if (hindiCount >= 4 && hindiCount > tamilCount * 1.5) {
                console.log(`[LanguageMismatch] Detected Hindi lyrics for expected Tamil song (Hindi tokens: ${hindiCount}, Tamil: ${tamilCount})`);
                return true;
            }
        }
        else if (lang === 'telugu') {
            if (tamilCount >= 3 && tamilCount > teluguCount * 1.5) {
                console.log(`[LanguageMismatch] Detected Tamil lyrics for expected Telugu song (Tamil tokens: ${tamilCount}, Telugu: ${teluguCount})`);
                return true;
            }
            if (hindiCount >= 4 && hindiCount > teluguCount * 1.5) {
                console.log(`[LanguageMismatch] Detected Hindi lyrics for expected Telugu song (Hindi tokens: ${hindiCount}, Telugu: ${teluguCount})`);
                return true;
            }
        }
        else if (lang === 'hindi') {
            if (tamilCount >= 3 && tamilCount > hindiCount)
                return true;
            if (teluguCount >= 3 && teluguCount > hindiCount)
                return true;
        }
        return false;
    }
    /**
     * Fetch authentic lyrics from JioSaavn Official Engine
     */
    static async fetchJioSaavnLyrics(title, artist, songId, targetLanguage, albumName) {
        try {
            const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('./clean-cdn-audio.service.js')));
            let lyricsText = null;
            if (songId) {
                const cleanId = songId.replace(/^saavn-/, '');
                lyricsText = await CleanCdnAudioService.getLyrics(cleanId);
                if (lyricsText && targetLanguage && this.isLyricsLanguageMismatch(lyricsText, targetLanguage)) {
                    console.log(`[JioSaavnLyrics] Lyrics for songId ${songId} had language mismatch with "${targetLanguage}". Resolving via search...`);
                    lyricsText = null;
                }
            }
            if (!lyricsText) {
                lyricsText = await CleanCdnAudioService.resolveLyrics(title, artist, targetLanguage, albumName);
            }
            if (lyricsText && targetLanguage && this.isLyricsLanguageMismatch(lyricsText, targetLanguage)) {
                console.log(`[JioSaavnLyrics] Discarding lyrics for "${title}" - language mismatch with "${targetLanguage}".`);
                return null;
            }
            if (lyricsText && this.isValidSongLyrics(lyricsText)) {
                console.log(`[JioSaavnLyrics] Found authentic lyrics for "${title}" (${lyricsText.length} chars)`);
                return {
                    lyrics: this.cleanLyricsText(lyricsText),
                    isSynced: false,
                    quality: 5
                };
            }
        }
        catch (err) {
            console.warn('[JioSaavnLyrics] Failed:', err.message);
        }
        return null;
    }
    /**
     * Fetch from LRCLib (BEST SOURCE - Provides accurate time-synced LRC with Language Verification)
     */
    static async fetchLRCLib(title, artist, durationSeconds, targetLanguage) {
        try {
            console.log(`[LRCLib] Searching for "${title}" by ${artist} (Language: ${targetLanguage || 'auto'})`);
            const lowerTitle = title.toLowerCase();
            let resolvedLang = targetLanguage;
            if (!resolvedLang) {
                if (lowerTitle.includes('(tamil)') || lowerTitle.includes('[tamil]') || lowerTitle.includes(' tamil'))
                    resolvedLang = 'tamil';
                else if (lowerTitle.includes('(telugu)') || lowerTitle.includes('[telugu]') || lowerTitle.includes(' telugu'))
                    resolvedLang = 'telugu';
                else if (lowerTitle.includes('(hindi)') || lowerTitle.includes('[hindi]') || lowerTitle.includes(' hindi'))
                    resolvedLang = 'hindi';
                else if (lowerTitle.includes('(malayalam)') || lowerTitle.includes('[malayalam]') || lowerTitle.includes(' malayalam'))
                    resolvedLang = 'malayalam';
                else if (lowerTitle.includes('(kannada)') || lowerTitle.includes('[kannada]') || lowerTitle.includes(' kannada'))
                    resolvedLang = 'kannada';
            }
            const cleanTitle = title.replace(/\(.*\)/g, '').replace(/\[.*\]/g, '').trim();
            const cleanArtist = artist.split(',')[0].split('&')[0].trim();
            // Search LRCLib catalog using multiple query strategies to find native language uploads
            const headers = { 'User-Agent': 'ZenifyMusicPlayer/2.5.0 (https://zenify.app)' };
            const candidateMap = new Map();
            // Query 1: Clean artist and title
            const searchPromises = [
                axios_1.default.get(`https://lrclib.net/api/search?artist_name=${encodeURIComponent(cleanArtist)}&track_name=${encodeURIComponent(cleanTitle)}`, { headers, timeout: 5000 })
                    .then(res => res.data).catch(() => [])
            ];
            // Query 2: If target language specified, search full text "Title Language" (e.g. "Powerhouse Tamil")
            if (resolvedLang) {
                searchPromises.push(axios_1.default.get(`https://lrclib.net/api/search?q=${encodeURIComponent(`${cleanTitle} ${resolvedLang}`)}`, { headers, timeout: 5000 })
                    .then(res => res.data).catch(() => []));
            }
            // Query 3: General query "Title Artist"
            searchPromises.push(axios_1.default.get(`https://lrclib.net/api/search?q=${encodeURIComponent(`${cleanTitle} ${cleanArtist}`)}`, { headers, timeout: 5000 })
                .then(res => res.data).catch(() => []));
            const searchResults = await Promise.all(searchPromises);
            for (const list of searchResults) {
                if (Array.isArray(list)) {
                    for (const item of list) {
                        if (item?.id && !candidateMap.has(item.id)) {
                            candidateMap.set(item.id, item);
                        }
                    }
                }
            }
            let bestCandidate = null;
            if (candidateMap.size > 0) {
                const candidates = Array.from(candidateMap.values());
                const scoredCandidates = candidates.map((item) => {
                    const text = (item.syncedLyrics || item.plainLyrics || '').trim();
                    if (!text || text.length < 20)
                        return { item, score: -999999 };
                    // Hard rejection for cross-language dubbed mismatches
                    if (resolvedLang && this.isLyricsLanguageMismatch(text, resolvedLang)) {
                        return { item, score: -999999 };
                    }
                    let score = 0;
                    if (item.syncedLyrics)
                        score += 1000;
                    else if (item.plainLyrics)
                        score += 200;
                    // Boost matching native script
                    if (resolvedLang === 'tamil' && /[\u0b80-\u0bff]/.test(text))
                        score += 3000;
                    if (resolvedLang === 'telugu' && /[\u0c00-\u0c7f]/.test(text))
                        score += 3000;
                    if (resolvedLang === 'hindi' && /[\u0900-\u097f]/.test(text))
                        score += 3000;
                    if (resolvedLang === 'malayalam' && /[\u0d00-\u0d7f]/.test(text))
                        score += 3000;
                    if (resolvedLang === 'kannada' && /[\u0c80-\u0cff]/.test(text))
                        score += 3000;
                    // Duration closeness bonus
                    if (durationSeconds && item.duration) {
                        const diff = Math.abs(item.duration - durationSeconds);
                        if (diff <= 3)
                            score += 500;
                        else if (diff <= 8)
                            score += 200;
                    }
                    // Artist name similarity
                    const itemArtist = (item.artistName || '').toLowerCase();
                    if (itemArtist.includes(cleanArtist.toLowerCase()))
                        score += 300;
                    return { item, score };
                });
                scoredCandidates.sort((a, b) => b.score - a.score);
                if (scoredCandidates.length > 0 && scoredCandidates[0].score > 0) {
                    bestCandidate = scoredCandidates[0].item;
                    console.log(`[LRCLib] Selected best candidate [score: ${scoredCandidates[0].score}] for language "${resolvedLang || 'universal'}": id ${bestCandidate.id} (track: ${bestCandidate.trackName}, artist: ${bestCandidate.artistName})`);
                }
            }
            // Fallback to strict /api/get only if search yielded no valid candidates and no language conflict
            if (!bestCandidate) {
                let getUrl = `https://lrclib.net/api/get?artist_name=${encodeURIComponent(cleanArtist)}&track_name=${encodeURIComponent(cleanTitle)}`;
                if (durationSeconds && durationSeconds > 0)
                    getUrl += `&duration=${durationSeconds}`;
                const getRes = await axios_1.default.get(getUrl, { headers, timeout: 3500 }).catch(() => null);
                if (getRes?.data) {
                    const candidateText = (getRes.data.syncedLyrics || getRes.data.plainLyrics || '');
                    if (!resolvedLang || !this.isLyricsLanguageMismatch(candidateText, resolvedLang)) {
                        bestCandidate = getRes.data;
                    }
                }
            }
            if (bestCandidate) {
                if (bestCandidate.syncedLyrics) {
                    console.log(`[LRCLib] Found language-verified SYNCED lyrics (${bestCandidate.syncedLyrics.length} chars)`);
                    return { lyrics: this.cleanLyricsText(bestCandidate.syncedLyrics), isSynced: true, quality: 5 };
                }
                else if (bestCandidate.plainLyrics) {
                    console.log(`[LRCLib] Found language-verified PLAIN lyrics (${bestCandidate.plainLyrics.length} chars)`);
                    return { lyrics: this.cleanLyricsText(bestCandidate.plainLyrics), isSynced: false, quality: 4 };
                }
            }
        }
        catch (err) {
            console.warn('[LRCLib] Failed:', err.message);
        }
        return null;
    }
    /**
     * Fetch lyrics from Musixmatch API
     */
    static async fetchMusixmatchLyrics(title, artist) {
        const apiKey = process.env.MUSIXMATCH_API_KEY;
        if (!apiKey) {
            console.log('[Musixmatch] API key not configured');
            return null;
        }
        try {
            console.log(`[Musixmatch] Searching for "${title}" by ${artist}`);
            // Search for track
            const searchRes = await axios_1.default.get('https://api.musixmatch.com/ws/1.1/matcher.lyrics.get', {
                params: {
                    q_track: title,
                    q_artist: artist,
                    apikey: apiKey
                },
                timeout: 5000
            });
            const lyricsBody = searchRes.data?.message?.body?.lyrics?.lyrics_body;
            if (lyricsBody) {
                // Musixmatch free tier has truncated lyrics
                const isTruncated = lyricsBody.includes('******* This Lyrics is NOT for Commercial use *******');
                const quality = isTruncated ? 3 : 5; // Lower quality if truncated
                console.log(`[Musixmatch] Found lyrics (${lyricsBody.length} chars, quality: ${quality})`);
                return {
                    lyrics: this.cleanLyricsText(lyricsBody),
                    quality
                };
            }
        }
        catch (err) {
            console.warn('[Musixmatch] Failed:', err.message);
        }
        return null;
    }
    /**
     * Fetch lyrics from AZLyrics (web scraping)
     */
    static async fetchAZLyrics(title, artist) {
        try {
            const cheerio = require('cheerio');
            // AZLyrics URL format: https://www.azlyrics.com/lyrics/artistname/songtitle.html
            const cleanArtist = artist.toLowerCase().replace(/[^a-z0-9]/g, '');
            const cleanTitle = title.toLowerCase().replace(/[^a-z0-9]/g, '');
            const url = `https://www.azlyrics.com/lyrics/${cleanArtist}/${cleanTitle}.html`;
            console.log(`[AZLyrics] Fetching from ${url}`);
            const response = await axios_1.default.get(url, {
                headers: {
                    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36'
                },
                timeout: 8000
            });
            const $ = cheerio.load(response.data);
            // AZLyrics has lyrics in a div without a class, after the ringtone div
            let lyricsText = '';
            $('div').each((i, el) => {
                const html = $(el).html();
                if (html && html.includes('<!-- Usage of azlyrics.com content')) {
                    lyricsText = $(el).text().trim();
                    return false; // break
                }
            });
            if (lyricsText && lyricsText.length > 50) {
                const cleaned = this.cleanLyricsText(lyricsText);
                console.log(`[AZLyrics] Found lyrics (${cleaned.length} chars)`);
                return { lyrics: cleaned, quality: 4 };
            }
        }
        catch (err) {
            console.warn('[AZLyrics] Failed:', err.message);
        }
        return null;
    }
    /**
     * Fetch lyrics from Lyrics.com
     */
    static async fetchLyricsDotCom(title, artist) {
        try {
            const cheerio = require('cheerio');
            // Search first
            const searchUrl = `https://www.lyrics.com/serp.php?st=${encodeURIComponent(title + ' ' + artist)}&qtype=1`;
            console.log(`[Lyrics.com] Searching...`);
            const searchRes = await axios_1.default.get(searchUrl, {
                headers: {
                    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36'
                },
                timeout: 5000
            });
            const $ = cheerio.load(searchRes.data);
            const firstResult = $('.best-matches .bm-case a').first().attr('href');
            if (!firstResult) {
                console.log('[Lyrics.com] No results found');
                return null;
            }
            const lyricsUrl = `https://www.lyrics.com${firstResult}`;
            console.log(`[Lyrics.com] Fetching from ${lyricsUrl}`);
            const lyricsRes = await axios_1.default.get(lyricsUrl, {
                headers: {
                    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36'
                },
                timeout: 5000
            });
            const $$ = cheerio.load(lyricsRes.data);
            const lyricsText = $$('#lyric-body-text').text().trim();
            if (lyricsText && lyricsText.length > 50) {
                const cleaned = this.cleanLyricsText(lyricsText);
                console.log(`[Lyrics.com] Found lyrics (${cleaned.length} chars)`);
                return { lyrics: cleaned, quality: 4 };
            }
        }
        catch (err) {
            console.warn('[Lyrics.com] Failed:', err.message);
        }
        return null;
    }
    /**
     * Fetch lyrics from Genius RapidAPI
     */
    static async fetchGeniusRapidApiLyrics(title, artist) {
        const rapidApiKey = await system_settings_service_1.SystemSettingsService.getGeniusApiKey();
        try {
            console.log(`[GeniusRapidAPI] Searching for "${title}" by ${artist}`);
            // 1. Search for track to get Genius ID
            const searchRes = await axios_1.default.get('https://genius-song-lyrics1.p.rapidapi.com/search/', {
                params: { q: `${artist} ${title}`, per_page: '1', page: '1' },
                headers: {
                    'x-rapidapi-key': rapidApiKey,
                    'x-rapidapi-host': 'genius-song-lyrics1.p.rapidapi.com'
                },
                timeout: 5000
            });
            // Strictly check that it's a song and matches the title
            const hits = searchRes.data?.hits || [];
            let trackId = null;
            const { LyricsSyncService } = await Promise.resolve().then(() => __importStar(require('./lyrics-sync.service.js')));
            for (const h of hits) {
                if (h.type === 'song' && h.result?.lyrics_state === 'complete') {
                    if (LyricsSyncService.isTitleMatch(title, h.result.title || '')) {
                        trackId = h.result.id;
                        break;
                    }
                }
            }
            if (!trackId) {
                console.log('[GeniusRapidAPI] No valid track found.');
                return null;
            }
            // 2. Fetch lyrics using the track ID
            const lyricsRes = await axios_1.default.get('https://genius-song-lyrics1.p.rapidapi.com/song/lyrics/', {
                params: { id: trackId },
                headers: {
                    'x-rapidapi-key': rapidApiKey,
                    'x-rapidapi-host': 'genius-song-lyrics1.p.rapidapi.com'
                },
                timeout: 5000
            });
            const htmlLyrics = lyricsRes.data?.lyrics?.lyrics?.body?.html;
            if (htmlLyrics) {
                // Convert HTML to plain text
                let plainText = htmlLyrics
                    .replace(/<br\s*[\/]?>/gi, '\n') // Replace <br> with newlines
                    .replace(/<p.*?>/gi, '') // Remove <p>
                    .replace(/<\/p>/gi, '\n\n') // Replace </p> with double newlines
                    .replace(/<[^>]+>/g, '') // Remove all other HTML tags
                    .replace(/&amp;/g, '&')
                    .replace(/&lt;/g, '<')
                    .replace(/&gt;/g, '>')
                    .replace(/&quot;/g, '"')
                    .replace(/&#39;/g, "'")
                    .trim();
                // Clean up excessive newlines
                plainText = plainText.replace(/\n{3,}/g, '\n\n');
                if (plainText.length > 50) {
                    const cleaned = this.cleanLyricsText(plainText);
                    console.log(`[GeniusRapidAPI] Found lyrics (${cleaned.length} chars).`);
                    return { lyrics: cleaned, quality: 5, isSynced: false };
                }
            }
        }
        catch (err) {
            console.warn('[GeniusRapidAPI] Failed:', err.message);
        }
        return null;
    }
    /**
     * Fetch lyrics from Musixmatch via RapidAPI proxy
     */
    static async fetchMusixmatchRapidApiLyrics(title, artist, duration) {
        const rapidApiKey = await system_settings_service_1.SystemSettingsService.getRapidApiKey();
        try {
            console.log(`[MusixmatchRapidAPI] Searching for "${title}" by ${artist}`);
            const params = { t: title, a: artist };
            if (duration) {
                const m = Math.floor(duration / 60);
                const s = duration % 60;
                params.d = `${m}:${s.toString().padStart(2, '0')}`;
            }
            const lyricsRes = await axios_1.default.get('https://musixmatch-lyrics-songs.p.rapidapi.com/songs/lyrics', {
                params,
                headers: {
                    'x-rapidapi-key': rapidApiKey,
                    'x-rapidapi-host': 'musixmatch-lyrics-songs.p.rapidapi.com'
                },
                timeout: 5000
            });
            if (lyricsRes.data && lyricsRes.data.success && lyricsRes.data.lyrics) {
                const lyrics = lyricsRes.data.lyrics;
                if (lyrics.length > 50) {
                    const cleaned = this.cleanLyricsText(lyrics);
                    console.log(`[MusixmatchRapidAPI] Found lyrics (${cleaned.length} chars).`);
                    return { lyrics: cleaned, quality: 4, isSynced: false };
                }
            }
        }
        catch (err) {
            console.warn('[MusixmatchRapidAPI] Failed:', err.message);
        }
        return null;
    }
    /**
     * Fetch lyrics from Genius RapidAPI version 5
     */
    static async fetchGeniusRapidApi5Lyrics(title, artist) {
        const rapidApiKey = await system_settings_service_1.SystemSettingsService.getGeniusApiKey();
        try {
            console.log(`[GeniusRapidAPI5] Searching for "${title}" by ${artist}`);
            const searchRes = await axios_1.default.get('https://genius-song-lyrics5.p.rapidapi.com/search', {
                params: { q: `${artist} ${title}` },
                headers: {
                    'x-rapidapi-key': rapidApiKey,
                    'x-rapidapi-host': 'genius-song-lyrics5.p.rapidapi.com'
                },
                timeout: 5000
            });
            const hits = searchRes.data?.data || [];
            const { LyricsSyncService } = await Promise.resolve().then(() => __importStar(require('./lyrics-sync.service.js')));
            const matchingTrack = Array.isArray(hits) ? hits.find((h) => LyricsSyncService.isTitleMatch(title, h.title || h.name || '')) : null;
            const trackId = matchingTrack?.id;
            if (!trackId) {
                return null;
            }
            const lyricsRes = await axios_1.default.get('https://genius-song-lyrics5.p.rapidapi.com/song/lyrics', {
                params: { id: trackId },
                headers: {
                    'x-rapidapi-key': rapidApiKey,
                    'x-rapidapi-host': 'genius-song-lyrics5.p.rapidapi.com'
                },
                timeout: 5000
            });
            const lyrics = lyricsRes.data?.data?.lyrics;
            if (lyrics && lyrics.length > 50) {
                const cleaned = this.cleanLyricsText(lyrics);
                console.log(`[GeniusRapidAPI5] Found lyrics (${cleaned.length} chars).`);
                return { lyrics: cleaned, quality: 5, isSynced: false };
            }
        }
        catch (err) {
            console.warn('[GeniusRapidAPI5] Failed:', err.message);
        }
        return null;
    }
    /**
     * Fetch lyrics from Spotify23 RapidAPI
     */
    static async fetchSpotifyRapidApiLyrics(title, artist, targetLanguage, albumName) {
        const rapidApiKey = await system_settings_service_1.SystemSettingsService.getSpotifyApiKey();
        try {
            console.log(`[SpotifyRapidAPI] Searching for "${title}" by ${artist} (lang: ${targetLanguage || 'auto'}, album: ${albumName || 'none'})`);
            // 1. Search for track to get Spotify ID (search with clean terms and evaluate top candidates)
            const cleanT = title.replace(/\(.*?\)/g, '').replace(/\[.*?\]/g, '').trim();
            const searchTerms = [cleanT, albumName, artist].filter(Boolean).join(' ');
            const searchRes = await axios_1.default.get('https://spotify23.p.rapidapi.com/search/', {
                params: { q: searchTerms, type: 'tracks', limit: 5 },
                headers: {
                    'x-rapidapi-key': rapidApiKey,
                    'x-rapidapi-host': 'spotify23.p.rapidapi.com'
                },
                timeout: 5000
            }).catch(() => null);
            const rawItems = searchRes?.data?.tracks?.items || [];
            const { LyricsSyncService } = await Promise.resolve().then(() => __importStar(require('./lyrics-sync.service.js')));
            let chosenTrackId = null;
            for (const item of rawItems) {
                const cand = item?.data;
                const trackName = cand?.name || '';
                if (!cand?.id || !LyricsSyncService.isTitleMatch(title, trackName))
                    continue;
                // Check for explicit conflicting language markers in Spotify title/album
                const lowerName = trackName.toLowerCase();
                const candAlbum = (cand?.albumOfTrack?.name || '').toLowerCase();
                if (targetLanguage) {
                    const normLang = targetLanguage.toLowerCase().trim();
                    if (normLang === 'tamil' && (lowerName.includes('telugu') || lowerName.includes('hindi') || candAlbum.includes('telugu') || candAlbum.includes('hindi'))) {
                        continue;
                    }
                    if (normLang === 'telugu' && (lowerName.includes('tamil') || lowerName.includes('hindi') || candAlbum.includes('tamil') || candAlbum.includes('hindi'))) {
                        continue;
                    }
                    if (normLang === 'hindi' && (lowerName.includes('tamil') || lowerName.includes('telugu') || candAlbum.includes('tamil') || candAlbum.includes('telugu'))) {
                        continue;
                    }
                }
                chosenTrackId = cand.id;
                break;
            }
            // Fallback to first track if title matches
            if (!chosenTrackId && rawItems.length > 0) {
                const first = rawItems[0]?.data;
                if (first?.id && LyricsSyncService.isTitleMatch(title, first?.name || '')) {
                    chosenTrackId = first.id;
                }
            }
            if (!chosenTrackId) {
                console.log('[SpotifyRapidAPI] No matching track found.');
                return null;
            }
            // 2. Try Spotify81 lyrics endpoint first (verified active)
            try {
                const s81Res = await axios_1.default.get('https://spotify81.p.rapidapi.com/track_lyrics', {
                    params: { id: chosenTrackId },
                    headers: {
                        'x-rapidapi-key': rapidApiKey,
                        'x-rapidapi-host': 'spotify81.p.rapidapi.com'
                    },
                    timeout: 5000
                });
                const s81Data = s81Res.data;
                const lines = s81Data?.lines || s81Data?.lyrics?.lines;
                if (lines && lines.length > 0) {
                    console.log(`[SpotifyRapidAPI] Found ${lines.length} lines via spotify81.`);
                    let lrcContent = "";
                    let hasSync = false;
                    lines.forEach((line) => {
                        if (line.startTimeMs && line.startTimeMs !== "0") {
                            hasSync = true;
                            const date = new Date(parseInt(line.startTimeMs));
                            const m = date.getUTCMinutes().toString().padStart(2, '0');
                            const s = date.getUTCSeconds().toString().padStart(2, '0');
                            const ms = Math.floor(date.getUTCMilliseconds() / 10).toString().padStart(2, '0');
                            lrcContent += `[${m}:${s}.${ms}] ${line.words || ''}\n`;
                        }
                        else {
                            lrcContent += `${line.words || ''}\n`;
                        }
                    });
                    if (lrcContent.trim()) {
                        if (targetLanguage && this.isLyricsLanguageMismatch(lrcContent, targetLanguage)) {
                            console.log(`[SpotifyRapidAPI] Discarding spotify81 lyrics due to language mismatch with "${targetLanguage}".`);
                        }
                        else {
                            return { lyrics: lrcContent.trim(), isSynced: hasSync, quality: 5 };
                        }
                    }
                }
            }
            catch (err) {
                console.warn('[SpotifyRapidAPI] spotify81 lyrics failed, trying fallback:', err.message);
            }
            // 3. Fallback: Spotify23 lyrics endpoint
            const lyricsRes = await axios_1.default.get('https://spotify23.p.rapidapi.com/track_lyrics/', {
                params: { id: chosenTrackId },
                headers: {
                    'x-rapidapi-key': rapidApiKey,
                    'x-rapidapi-host': 'spotify23.p.rapidapi.com'
                },
                timeout: 5000
            });
            const data = lyricsRes.data;
            if (data && data.lyrics && data.lyrics.lines) {
                console.log(`[SpotifyRapidAPI] Found lyrics with ${data.lyrics.lines.length} lines.`);
                let lrcContent = "";
                let hasSync = false;
                data.lyrics.lines.forEach((line) => {
                    if (line.startTimeMs && line.startTimeMs !== "0") {
                        hasSync = true;
                        const date = new Date(parseInt(line.startTimeMs));
                        const m = date.getUTCMinutes().toString().padStart(2, '0');
                        const s = date.getUTCSeconds().toString().padStart(2, '0');
                        const ms = Math.floor(date.getUTCMilliseconds() / 10).toString().padStart(2, '0');
                        lrcContent += `[${m}:${s}.${ms}] ${line.words}\n`;
                    }
                    else {
                        lrcContent += `${line.words}\n`;
                    }
                });
                if (targetLanguage && this.isLyricsLanguageMismatch(lrcContent, targetLanguage)) {
                    console.log(`[SpotifyRapidAPI] Discarding spotify23 lyrics due to language mismatch with "${targetLanguage}".`);
                    return null;
                }
                return {
                    lyrics: lrcContent.trim(),
                    isSynced: hasSync,
                    quality: 5
                };
            }
        }
        catch (err) {
            console.warn('[SpotifyRapidAPI] Failed:', err.message);
        }
        return null;
    }
    /**
     * Get cached lyrics or fetch from multiple sources
     */
    static async getLyricsWithCache(title, artist, durationSeconds, isrc) {
        const cacheKey = `${artist}:${title}:${durationSeconds || 0}`.toLowerCase().replace(/\s+/g, '');
        // Check cache
        const cached = this.lyricsCache.get(cacheKey);
        if (cached && cached.expires > Date.now()) {
            console.log(`[LyricsCache] Cache hit for "${title}"`);
            return {
                lyrics: cached.lyrics,
                isSynced: cached.isSynced,
                source: cached.source + ' (cached)',
                quality: cached.quality
            };
        }
        // 1. Try lrc.red first (Primary: exact word-by-word syllable timings)
        const lrcRedResult = await this.fetchLrcRed(title, artist, isrc);
        if (lrcRedResult && lrcRedResult.isSynced) {
            this.lyricsCache.set(cacheKey, {
                ...lrcRedResult,
                source: 'lrc.red (Word-by-word)',
                expires: Date.now() + this.CACHE_TTL
            });
            return { ...lrcRedResult, source: 'lrc.red (Word-by-word)' };
        }
        // 2. Try Better Lyrics (Apple Music pristine TTML word-level timings)
        const betterLyricsResult = await this.fetchBetterLyrics(title, artist, durationSeconds, undefined, isrc);
        if (betterLyricsResult && betterLyricsResult.isSynced) {
            this.lyricsCache.set(cacheKey, {
                ...betterLyricsResult,
                source: betterLyricsResult.source,
                expires: Date.now() + this.CACHE_TTL
            });
            return { ...betterLyricsResult };
        }
        // 3. Try Unison (Crowdsourced / composer synchronized lyrics)
        const unisonResult = await this.fetchUnison(title, artist, durationSeconds, isrc);
        if (unisonResult && unisonResult.isSynced) {
            this.lyricsCache.set(cacheKey, {
                ...unisonResult,
                source: unisonResult.source,
                expires: Date.now() + this.CACHE_TTL
            });
            return { ...unisonResult };
        }
        // 4. Try LRCLib (Line synced with instrumental separations)
        const lrcResult = await this.fetchLRCLib(title, artist, durationSeconds);
        if (lrcResult && lrcResult.isSynced) {
            this.lyricsCache.set(cacheKey, {
                ...lrcResult,
                source: 'LRCLib',
                expires: Date.now() + this.CACHE_TTL
            });
            return { ...lrcResult, source: 'LRCLib' };
        }
        // Try multiple sources in parallel
        const fetchPromises = [
            this.fetchBetterLyrics(title, artist, durationSeconds, undefined, isrc),
            this.fetchUnison(title, artist, durationSeconds, isrc),
            this.fetchSpotifyRapidApiLyrics(title, artist).then(r => r ? { ...r, source: 'Spotify RapidAPI' } : null),
            this.fetchGeniusRapidApiLyrics(title, artist).then(r => r ? { ...r, source: 'Genius RapidAPI 1' } : null),
            this.fetchGeniusRapidApi5Lyrics(title, artist).then(r => r ? { ...r, source: 'Genius RapidAPI 5' } : null),
            this.fetchLRCLib(title, artist, durationSeconds).then(r => r ? { ...r, source: 'LRCLib' } : null),
            this.fetchMusixmatchRapidApiLyrics(title, artist, durationSeconds).then(r => r ? { ...r, source: 'Musixmatch RapidAPI' } : null),
            this.fetchMusixmatchLyrics(title, artist).then(r => r ? { ...r, isSynced: false, source: 'Musixmatch' } : null),
            this.fetchAZLyrics(title, artist).then(r => r ? { ...r, isSynced: false, source: 'AZLyrics' } : null),
            this.fetchLyricsDotCom(title, artist).then(r => r ? { ...r, isSynced: false, source: 'Lyrics.com' } : null),
        ];
        const results = await Promise.allSettled(fetchPromises);
        // Find best result (highest quality)
        let bestResult = lrcResult ? { ...lrcResult, source: 'LRCLib' } : null;
        for (const result of results) {
            if (result.status === 'fulfilled' && result.value) {
                if (!bestResult || result.value.quality > bestResult.quality) {
                    bestResult = result.value;
                }
            }
        }
        // Cache the result
        if (bestResult) {
            this.lyricsCache.set(cacheKey, {
                lyrics: bestResult.lyrics,
                isSynced: bestResult.isSynced,
                source: bestResult.source,
                quality: bestResult.quality,
                expires: Date.now() + this.CACHE_TTL
            });
            console.log(`[LyricsCache] Cached lyrics from ${bestResult.source} (quality: ${bestResult.quality})`);
        }
        return bestResult;
    }
    /**
     * Calculate lyrics quality score (1-5)
     */
    static calculateQualityScore(lyrics, title, artist) {
        let score = 3; // Base score
        // Length check
        if (lyrics.length < 100)
            score -= 1;
        if (lyrics.length > 500)
            score += 1;
        // Structure check (has verse/chorus markers)
        if (/\[(Verse|Chorus|Bridge|Hook|Intro|Outro)/i.test(lyrics))
            score += 1;
        // Contains title or artist name (good sign)
        if (lyrics.toLowerCase().includes(title.toLowerCase().slice(0, 10)))
            score += 0.5;
        // Has proper line breaks
        const lines = lyrics.split('\n').filter(l => l.trim().length > 0);
        if (lines.length > 10 && lines.length < 200)
            score += 0.5;
        return Math.min(5, Math.max(1, score));
    }
    /**
     * Clear cache (for testing or maintenance)
     */
    static clearCache() {
        this.lyricsCache.clear();
        console.log('[LyricsCache] Cache cleared');
    }
    /**
     * Get cache stats
     */
    static getCacheStats() {
        const entries = Array.from(this.lyricsCache.entries()).map(([key, value]) => ({
            key,
            isSynced: value.isSynced,
            source: value.source,
            quality: value.quality
        }));
        return {
            size: this.lyricsCache.size,
            entries
        };
    }
}
exports.LyricsEnhancementService = LyricsEnhancementService;
