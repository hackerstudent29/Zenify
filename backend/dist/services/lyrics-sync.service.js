"use strict";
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
exports.LyricsSyncService = void 0;
const axios_1 = __importDefault(require("axios"));
const ai_lyrics_service_1 = require("./ai-lyrics.service");
const fs_1 = __importDefault(require("fs"));
const path_1 = __importDefault(require("path"));
const os_1 = __importDefault(require("os"));
const cheerio = __importStar(require("cheerio"));
class LyricsSyncService {
    /**
     * Aggressively scrubs unwanted text like "Lyrics for X", "Submit Corrections", etc.
     */
    static cleanLyricsText(lyrics) {
        if (!lyrics)
            return '';
        // Normalize line breaks
        let clean = lyrics.replace(/\r\n/g, '\n');
        // Strip Genius contributor prefix (e.g. "227 ContributorsTranslations... [Verse 1]")
        if (/^\d+\s+Contributors/i.test(clean)) {
            if (clean.includes('[')) {
                clean = clean.replace(/^\d+\s+Contributors.*?(?=\[)/gis, '');
            }
            else {
                clean = clean.replace(/^\d+\s+Contributors.*?\n/is, '');
            }
        }
        // Remove trailing "Submit Corrections"
        clean = clean.replace(/Submit Corrections.*/gis, '');
        // Remove Musixmatch commercial text
        clean = clean.replace(/\*{7}.*?\*{7}/gs, '');
        // Remove "Lyrics for [Song] by [Artist]" header
        clean = clean.replace(/^.*Lyrics for.*?by.*?\n+/i, '');
        // Remove "Paroles de la chanson" header
        clean = clean.replace(/^.*Paroles de la chanson.*?\n+/i, '');
        // Remove "Writer(s): " footers
        clean = clean.replace(/Writer\(s\):.*/gis, '');
        // Remove AZLyrics usage warnings
        clean = clean.replace(/<!-- Usage of azlyrics.*?-->/gis, '');
        // Remove Genius specific "Embed" at the end
        clean = clean.replace(/\d*Embed$/i, '');
        // Remove "You might also like"
        clean = clean.replace(/You might also like/gi, '');
        return clean.trim();
    }
    /**
     * Strictly verifies whether an external search result / video / track title
     * accurately corresponds to the target song title, preventing cross-song lyric contamination.
     */
    static isTitleMatch(targetTitle, candidateTitle) {
        if (!targetTitle || !candidateTitle)
            return false;
        const clean = (s) => {
            return s
                .toLowerCase()
                // Strip bracketed descriptors like (Official Video), [Lyric Video], (From "Beast"), etc.
                .replace(/\s*[\(\[\{].*?[\)\]\}]/g, ' ')
                // Strip common metadata / noise keywords
                .replace(/\b(official|audio|lyric|lyrics|video|full|song|ost|theme|bgm|remix|edit|version|feat|ft|visualizer|hd|4k)\b/gi, ' ')
                // Replace non-alphanumeric with spaces
                .replace(/[^a-z0-9]/gi, ' ')
                .replace(/\s+/g, ' ')
                .trim();
        };
        const targetClean = clean(targetTitle);
        const candidateClean = clean(candidateTitle);
        if (!targetClean || !candidateClean)
            return false;
        // Exact match
        if (targetClean === candidateClean)
            return true;
        // Split words
        const targetWords = targetClean.split(' ').filter(w => w.length > 1);
        const candidateWords = candidateClean.split(' ').filter(w => w.length > 1);
        if (targetWords.length === 0 || candidateWords.length === 0)
            return false;
        const matchedWords = targetWords.filter(tw => candidateWords.includes(tw));
        // If target has 1 word (e.g. "Veera"), candidate must contain that word
        if (targetWords.length === 1) {
            return candidateWords.includes(targetWords[0]) && candidateWords.length <= 4;
        }
        // If multiple words in target (e.g. "Rise of Veera"):
        // At least 60% of significant words in target MUST match
        const matchRatio = matchedWords.length / targetWords.length;
        if (matchRatio >= 0.6) {
            return true;
        }
        // Substring match for continuous titles
        const targetCompact = targetClean.replace(/\s/g, '');
        const candidateCompact = candidateClean.replace(/\s/g, '');
        if (candidateCompact.includes(targetCompact) || targetCompact.includes(candidateCompact)) {
            const minLen = Math.min(targetCompact.length, candidateCompact.length);
            const maxLen = Math.max(targetCompact.length, candidateCompact.length);
            if (minLen / maxLen >= 0.6)
                return true;
        }
        return false;
    }
    /**
     * Parse raw LRC string into structured array.
     */
    static parseLRC(lrc) {
        const lines = lrc.split('\n');
        const rawItems = [];
        const timeRegex = /^[\(\[\<]?\s*(\d{1,2}:\d{2}(?::\d{2})?(?:[.,]\d{1,3})?)(?:\s*(?:-|-->)\s*(\d{1,2}:\d{2}(?::\d{2})?(?:[.,]\d{1,3})?))?\s*[\)\]\>]?\s*(?::|-)?\s*(.*)/;
        const wordTagRegex = /<(\d{1,2}:\d{2}(?::\d{2})?(?:[.,]\d{1,3})?)>([^<]*)/g;
        const parseTime = (timeStr) => {
            timeStr = timeStr.replace(/,/g, '.');
            const parts = timeStr.trim().split(':');
            if (parts.length === 2) {
                const mins = parseInt(parts[0], 10);
                const secs = parseFloat(parts[1]);
                if (isNaN(mins) || isNaN(secs))
                    return null;
                return mins * 60 + secs;
            }
            else if (parts.length === 3) {
                const hrs = parseInt(parts[0], 10);
                const mins = parseInt(parts[1], 10);
                const secs = parseFloat(parts[2]);
                if (isNaN(hrs) || isNaN(mins) || isNaN(secs))
                    return null;
                return hrs * 3600 + mins * 60 + secs;
            }
            else if (parts.length === 1) {
                const secs = parseFloat(parts[0]);
                if (isNaN(secs))
                    return null;
                return secs;
            }
            return null;
        };
        for (let line of lines) {
            line = line.trim();
            if (!line)
                continue;
            const match = timeRegex.exec(line);
            if (match) {
                const timeInSeconds = parseTime(match[1]);
                if (timeInSeconds !== null) {
                    const endFromHeader = match[2] ? parseTime(match[2]) || undefined : undefined;
                    const rawText = match[3] || '';
                    // Explicit instrumental / interlude indicators
                    const isInst = /^[♪♫♩♬\s\.\-]+$/.test(rawText) ||
                        /^\s*[\(\[\{]?(instrumental|solo|music|interlude|bgm)[\)\]\}]?\s*$/i.test(rawText) ||
                        rawText.includes('• • •');
                    if (isInst) {
                        rawItems.push({
                            time: timeInSeconds,
                            endTime: endFromHeader,
                            text: '• • •',
                            isInterlude: true
                        });
                        continue;
                    }
                    // Empty timestamp line marking end of line or instrumental gap
                    if (!rawText.trim() || rawText.trim() === '//') {
                        rawItems.push({
                            time: timeInSeconds,
                            endTime: endFromHeader,
                            text: '',
                            isEmptyDelimiter: true
                        });
                        continue;
                    }
                    // Word-by-word syllable tags: <00:27.40>I <00:27.55>been
                    let words = [];
                    let displayText = rawText;
                    if (rawText.includes('<') && rawText.includes('>')) {
                        let wMatch;
                        while ((wMatch = wordTagRegex.exec(rawText)) !== null) {
                            const wTime = parseTime(wMatch[1]);
                            const wText = wMatch[2];
                            if (wTime !== null && wText) {
                                words.push({
                                    word: wText.trim(),
                                    time: wTime
                                });
                            }
                        }
                        for (let w = 0; w < words.length; w++) {
                            if (w < words.length - 1) {
                                words[w].endTime = words[w + 1].time;
                            }
                        }
                        displayText = rawText.replace(/<\d{1,2}:\d{2}(?::\d{2})?(?:[.,]\d{1,3})?>/g, ' ').replace(/\s+/g, ' ').trim();
                    }
                    let cleaned = this.cleanLyricsText(displayText);
                    if (cleaned && !cleaned.match(/^\[.*\]$/)) {
                        rawItems.push({
                            time: timeInSeconds,
                            endTime: endFromHeader,
                            text: cleaned,
                            words: words.length > 0 ? words : undefined
                        });
                    }
                }
            }
        }
        rawItems.sort((a, b) => a.time - b.time);
        const result = [];
        for (let i = 0; i < rawItems.length; i++) {
            const curr = rawItems[i];
            if (curr.isEmptyDelimiter) {
                if (result.length > 0 && !result[result.length - 1].endTime) {
                    result[result.length - 1].endTime = curr.time;
                }
                const next = rawItems[i + 1];
                if (next && (next.time - curr.time) >= 4.0) {
                    result.push({
                        time: curr.time,
                        endTime: next.time,
                        text: '• • •',
                        isInterlude: true
                    });
                }
                continue;
            }
            result.push({
                time: curr.time,
                endTime: curr.endTime,
                text: curr.text,
                isInterlude: curr.isInterlude,
                words: curr.words
            });
        }
        for (let i = 0; i < result.length; i++) {
            const curr = result[i];
            const next = result[i + 1];
            if (!curr.endTime && next) {
                curr.endTime = next.time;
            }
            if (curr.words && curr.words.length > 0) {
                const lastWord = curr.words[curr.words.length - 1];
                if (!lastWord.endTime) {
                    lastWord.endTime = curr.endTime ? Math.min(lastWord.time + 1.5, curr.endTime) : lastWord.time + 1.2;
                }
            }
        }
        return result;
    }
    /**
     * Parse WebVTT (.vtt) format into structured array.
     * Handles YouTube auto-generated captions which use overlapping rolling windows.
     */
    static parseVTT(vttText) {
        const lines = vttText.split(/\r?\n/);
        const rawCues = [];
        const timeRegex = /(?:(\d{2}):)?(\d{2}):(\d{2})[.,](\d{3})\s*-->\s*(?:(\d{2}):)?(\d{2}):(\d{2})[.,](\d{3})/;
        let currentStart = null;
        let currentEnd = null;
        let currentTextLines = [];
        const parseTime = (h, m, s, ms) => {
            return (h ? parseInt(h) : 0) * 3600 + parseInt(m) * 60 + parseInt(s) + parseInt(ms) / 1000;
        };
        for (let i = 0; i < lines.length; i++) {
            const line = lines[i].trim();
            if (!line || line === 'WEBVTT' || line.startsWith('Kind:') || line.startsWith('Language:') || line.startsWith('NOTE'))
                continue;
            const match = timeRegex.exec(line);
            if (match) {
                // Save previous cue
                if (currentStart !== null && currentEnd !== null && currentTextLines.length > 0) {
                    const text = currentTextLines.join(' ').trim();
                    if (text)
                        rawCues.push({ start: currentStart, end: currentEnd, text });
                }
                currentStart = parseTime(match[1], match[2], match[3], match[4]);
                currentEnd = parseTime(match[5], match[6], match[7], match[8]);
                currentTextLines = [];
            }
            else if (currentStart !== null) {
                // Strip all HTML tags (including positioning like <00:00:01.000><c> etc.)
                const cleanLine = line
                    .replace(/<\d{2}:\d{2}:\d{2}\.\d{3}>/g, '') // timestamp tags
                    .replace(/<[^>]+>/g, '') // all other HTML tags
                    .trim();
                if (cleanLine) {
                    currentTextLines.push(cleanLine);
                }
            }
        }
        // Push last cue
        if (currentStart !== null && currentEnd !== null && currentTextLines.length > 0) {
            const text = currentTextLines.join(' ').trim();
            if (text)
                rawCues.push({ start: currentStart, end: currentEnd, text });
        }
        // Sort cues by start time
        rawCues.sort((a, b) => a.start - b.start);
        // YouTube auto-captions: deduplicate overlapping/rolling cues
        // Each cue typically shows the last N words with the same end text
        // We only keep cues that add NEW content not seen in the previous cue
        const deduped = [];
        let prevText = '';
        for (const cue of rawCues) {
            const cueText = cue.text.trim();
            // Filter out pure instrumental/noise placeholders
            if (/^[.\s\u266a\u266b\u2669\u266c♪♫♩♬]+$/.test(cueText))
                continue;
            if (/^\[.*\]$/.test(cueText))
                continue;
            if (/^\(.*\)$/.test(cueText))
                continue;
            // Skip if this cue text ends the same way as the last kept text
            // (rolling window duplicate)
            const normalizedCue = cueText.toLowerCase().replace(/[^a-z0-9\u0b80-\u0bff]/g, '');
            const normalizedPrev = prevText.toLowerCase().replace(/[^a-z0-9\u0b80-\u0bff]/g, '');
            if (normalizedPrev && normalizedCue === normalizedPrev)
                continue;
            // Check if this is just an overlap (prev text contains the new text at the end)
            if (normalizedPrev.endsWith(normalizedCue) && normalizedCue.length < normalizedPrev.length * 0.8)
                continue;
            deduped.push({ time: cue.start, text: cueText });
            prevText = cueText;
        }
        // Further dedup: remove entries where the text is identical and timestamps are within 2s
        const result = [];
        for (let i = 0; i < deduped.length; i++) {
            const curr = deduped[i];
            if (result.length > 0) {
                const last = result[result.length - 1];
                const normalizedCurr = curr.text.toLowerCase().replace(/\s+/g, ' ');
                const normalizedLast = last.text.toLowerCase().replace(/\s+/g, ' ');
                // Skip if same (or nearly same) text within 2 seconds
                if (normalizedCurr === normalizedLast && (curr.time - last.time) < 2)
                    continue;
            }
            result.push({ time: curr.time, text: curr.text });
        }
        return result;
    }
    /**
     * Download and extract synced lyrics from YouTube video subtitles.
     */
    static async fetchYouTubeSubtitles(title, artist, videoUrl, duration, songLang = 'english') {
        try {
            const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('./external-metadata.service.js')));
            let finalUrl = videoUrl;
            const isYt = finalUrl && (finalUrl.includes('youtube.com') || finalUrl.includes('youtu.be'));
            if (!isYt) {
                console.log(`[LyricsSync/YT] Searching YouTube for subtitles match: "${artist} - ${title} lyrics"`);
                try {
                    const searchRes = await ExternalMetadataService.execYtDlp('--dump-json --flat-playlist --no-warnings', `ytsearch5:${artist} ${title} lyrics`);
                    const lines = searchRes.trim().split('\n').filter(l => l.trim());
                    let bestVideo = null;
                    for (const line of lines) {
                        try {
                            const video = JSON.parse(line);
                            if (video && video.id && video.title) {
                                if (!this.isTitleMatch(title, video.title)) {
                                    console.log(`[LyricsSync/YT] Skipping candidate "${video.title}" - title mismatch with "${title}"`);
                                    continue;
                                }
                                if (duration && Math.abs(video.duration - duration) >= 10) {
                                    console.log(`[LyricsSync/YT] Skipping candidate "${video.title}" due to duration difference: video ${video.duration}s vs track ${duration}s`);
                                    continue;
                                }
                                bestVideo = video;
                                break;
                            }
                        }
                        catch (e) { }
                    }
                    if (bestVideo) {
                        finalUrl = `https://www.youtube.com/watch?v=${bestVideo.id}`;
                        console.log(`[LyricsSync/YT] Found lyrics video: ${finalUrl}`);
                    }
                }
                catch (searchErr) {
                    console.warn(`[LyricsSync/YT] Search failed:`, searchErr.message);
                }
            }
            else if (finalUrl && duration) {
                try {
                    const infoRes = await ExternalMetadataService.execYtDlp('--dump-json --no-playlist --no-warnings', finalUrl);
                    const video = JSON.parse(infoRes);
                    if (video && video.duration && Math.abs(video.duration - duration) >= 10) {
                        console.log(`[LyricsSync/YT] Rejected direct YouTube video due to duration mismatch: video ${video.duration}s vs track ${duration}s`);
                        return null;
                    }
                }
                catch (e) {
                    console.warn(`[LyricsSync/YT] Could not verify direct video duration:`, e.message);
                }
            }
            if (!finalUrl || !(finalUrl.includes('youtube.com') || finalUrl.includes('youtu.be'))) {
                return null;
            }
            const tempDir = os_1.default.tmpdir();
            const fileId = `subs-${Date.now()}-${Math.floor(Math.random() * 10000)}`;
            const outputStem = path_1.default.join(tempDir, fileId);
            console.log(`[LyricsSync/YT] Attempting subtitle download for: ${finalUrl}`);
            await ExternalMetadataService.execYtDlp('--write-subs --write-auto-subs --skip-download --ignore-errors --sub-format vtt --sub-langs en,ta,hi,ml,te,en-orig,ta-orig,en-IN,ta-IN,all', finalUrl, outputStem);
            const files = fs_1.default.readdirSync(tempDir).filter(f => f.startsWith(fileId) && f.endsWith('.vtt'));
            if (files.length === 0) {
                console.log(`[LyricsSync/YT] No subtitle files found on disk for ${finalUrl}`);
                return null;
            }
            const bestFile = files.sort((a, b) => {
                const rank = (f) => {
                    const low = f.toLowerCase();
                    if (songLang === 'tamil') {
                        // For Tamil songs, prefer Tamil subtitles, then English
                        if (low.includes('.ta.vtt') || low.includes('.ta-orig.vtt') || low.includes('.ta-in.vtt'))
                            return 1;
                        if (low.includes('.en.vtt') || low.includes('.en-orig.vtt') || low.includes('.en-in.vtt'))
                            return 2;
                        if (low.includes('.hi.vtt'))
                            return 3;
                    }
                    else {
                        // For English (and other) songs, always prefer English subtitles
                        if (low.includes('.en.vtt') || low.includes('.en-orig.vtt') || low.includes('.en-in.vtt'))
                            return 1;
                        if (low.includes('.en-us.vtt') || low.includes('.en-gb.vtt'))
                            return 2;
                    }
                    return 10;
                };
                return rank(a) - rank(b);
            })[0];
            const filePath = path_1.default.join(tempDir, bestFile);
            console.log(`[LyricsSync/YT] Parsing subtitle file: ${bestFile}`);
            const content = fs_1.default.readFileSync(filePath, 'utf-8');
            files.forEach(f => {
                try {
                    fs_1.default.unlinkSync(path_1.default.join(tempDir, f));
                }
                catch { }
            });
            const parsed = this.parseVTT(content);
            if (parsed && parsed.length > 0) {
                const rawLrc = parsed.map(line => {
                    const m = Math.floor(line.time / 60);
                    const s = Math.floor(line.time % 60);
                    const ms = Math.floor((line.time % 1) * 100);
                    return `[${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}.${String(ms).padStart(2, '0')}] ${line.text}`;
                }).join('\n');
                if (rawLrc && !this.isLyricsLanguageAcceptable(rawLrc, songLang)) {
                    console.log(`[LyricsSync/YT] Rejected subtitles due to language mismatch: songLang is ${songLang}`);
                    return null;
                }
                console.log(`[LyricsSync/YT] Parsed ${parsed.length} lines.`);
                return { syncedTokens: parsed, rawLrc };
            }
        }
        catch (err) {
            console.warn(`[LyricsSync/YT] Subtitles extraction failed:`, err.message);
        }
        return null;
    }
    /**
     * Scrape plain text lyrics from Genius.com.
     */
    static async scrapeGeniusLyrics(title, artist, songLang = 'english') {
        try {
            const query = `${artist} ${title}`;
            console.log(`[LyricsSync/Genius] Searching Genius for "${query}"`);
            const searchUrl = `https://genius.com/api/search/multi?q=${encodeURIComponent(query)}`;
            const searchRes = await axios_1.default.get(searchUrl, {
                headers: {
                    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
                    'Accept': 'application/json'
                },
                timeout: 5000
            });
            const sections = searchRes.data?.response?.sections;
            const songSection = sections?.find((s) => s.type === 'song');
            const hits = songSection?.hits;
            if (!hits || hits.length === 0) {
                console.log(`[LyricsSync/Genius] No hits found.`);
                return null;
            }
            // If the song is English or Tamil, strictly filter out translations
            const bestHit = hits.find((h) => {
                const hitTitle = h.result?.title || '';
                if (!this.isTitleMatch(title, hitTitle)) {
                    return false;
                }
                const titleLower = hitTitle.toLowerCase();
                const pathLower = (h.result?.path || '').toLowerCase();
                const isTranslation = titleLower.includes('translation') ||
                    titleLower.includes('çeviri') ||
                    titleLower.includes('traducc') ||
                    titleLower.includes('traduz') ||
                    titleLower.includes('traduc') ||
                    titleLower.includes('türkçe') ||
                    titleLower.includes('turkish') ||
                    titleLower.includes('german') ||
                    titleLower.includes('spanish') ||
                    titleLower.includes('french') ||
                    titleLower.includes('russian') ||
                    titleLower.includes('portuguese') ||
                    pathLower.includes('translation') ||
                    pathLower.includes('ceviri') ||
                    pathLower.includes('tradu');
                return (songLang === 'english' || songLang === 'tamil') ? !isTranslation : true;
            })?.result;
            if (!bestHit) {
                console.log(`[LyricsSync/Genius] No Genius hits matching title "${title}" found.`);
                return null;
            }
            console.log(`[LyricsSync/Genius] Found match: "${bestHit.title}" by ${bestHit.primary_artist?.name}`);
            const pageRes = await axios_1.default.get(bestHit.url, {
                headers: {
                    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36'
                },
                timeout: 8000
            });
            const $ = cheerio.load(pageRes.data);
            let lyricsText = '';
            $('[class^="Lyrics__Container"]').each((i, el) => {
                $(el).find('br').replaceWith('\n');
                lyricsText += $(el).text() + '\n';
            });
            if (!lyricsText.trim()) {
                lyricsText = $('.lyrics').text();
            }
            const cleaned = lyricsText.trim();
            if (cleaned) {
                if (!this.isLyricsLanguageAcceptable(cleaned, songLang)) {
                    console.log(`[LyricsSync/Genius] Rejected Genius lyrics due to language mismatch: songLang is ${songLang}`);
                    return null;
                }
                console.log(`[LyricsSync/Genius] Scraped lyrics (${cleaned.length} chars).`);
                return cleaned;
            }
        }
        catch (e) {
            console.warn(`[LyricsSync/Genius] Scraping failed:`, e.message);
        }
        return null;
    }
    /**
     * Search YouTube lyrics video description to extract plain text lyrics when APIs have no records.
     */
    static async scrapeLyricsFromYouTubeDescription(title, artist, songLang = 'english') {
        try {
            const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('./external-metadata.service.js')));
            const searchRes = await ExternalMetadataService.execYtDlp('--dump-json --flat-playlist --no-warnings', `ytsearch3:${artist} ${title} lyrics`);
            const lines = searchRes.trim().split('\n').filter(l => l.trim());
            for (const line of lines) {
                try {
                    const video = JSON.parse(line);
                    if (video && video.id && video.title) {
                        if (!this.isTitleMatch(title, video.title)) {
                            console.log(`[LyricsSync/YTDesc] Skipping candidate "${video.title}" - title mismatch with "${title}"`);
                            continue;
                        }
                        const infoRes = await ExternalMetadataService.execYtDlp('--dump-json --no-playlist --no-warnings', `https://www.youtube.com/watch?v=${video.id}`);
                        const fullVideo = JSON.parse(infoRes);
                        const desc = fullVideo.description || '';
                        if (desc && desc.length > 150) {
                            // Only extract if there is an explicit LYRICS section marker in the description!
                            const lyricsMarkerMatch = desc.match(/(?:^|\n)\s*(?:lyrics|song lyrics|lyrics in (?:english|tamil|hindi|telugu))\s*[:\-—]*\s*\n([\s\S]+)/i);
                            if (lyricsMarkerMatch && lyricsMarkerMatch[1]) {
                                const rawCandidate = lyricsMarkerMatch[1].split(/(?:\n\s*(?:credits|cast & crew|movie credits|audio rights|follow us|stream now|available on|audio on|copyright))/i)[0];
                                const candidateLines = rawCandidate.split('\n').map((l) => l.trim()).filter((l) => l.length > 0 && !l.startsWith('http'));
                                if (candidateLines.length >= 6) {
                                    const candidateText = candidateLines.join('\n');
                                    const { LyricsEnhancementService } = await Promise.resolve().then(() => __importStar(require('./lyrics-enhancement.service.js')));
                                    if (LyricsEnhancementService.isValidSongLyrics(candidateText) && this.isLyricsLanguageAcceptable(candidateText, songLang)) {
                                        console.log(`[LyricsSync/YTDesc] Verified genuine lyrics section from description for "${title}"`);
                                        return candidateText;
                                    }
                                }
                            }
                        }
                    }
                }
                catch (vErr) { }
            }
        }
        catch (e) {
            console.warn(`[LyricsSync/YTDesc] Description search failed:`, e.message);
        }
        return null;
    }
    /**
     * Helper to verify if the lyrics language matches our acceptable set for the song's language.
     */
    static isLyricsLanguageAcceptable(rawLrc, songLang) {
        const textLang = this.detectLyricsTextLanguage(rawLrc);
        if (songLang === 'english') {
            return textLang === 'english' || textLang === 'other';
        }
        if (songLang === 'tamil') {
            // Tamil songs should only accept Tamil script or Romanized Tamil ('other').
            // Reject 'english' to prevent accepting English translations.
            return textLang === 'tamil' || textLang === 'other';
        }
        return true;
    }
    static stagePipelineCache = new Map();
    /**
     * Executes an async operation with an 8-second timeout and retry with backoff.
     */
    static async withStageTimeout(operation, stageName, timeoutMs = 8000, maxRetries = 1) {
        let attempt = 0;
        while (attempt <= maxRetries) {
            try {
                let timer;
                const timeoutPromise = new Promise((resolve) => {
                    timer = setTimeout(() => {
                        console.warn(`[LyricsPipeline] ${stageName} (attempt ${attempt + 1}) timed out after ${timeoutMs}ms`);
                        resolve(null);
                    }, timeoutMs);
                });
                const res = await Promise.race([
                    operation().then(val => {
                        clearTimeout(timer);
                        return val;
                    }).catch(err => {
                        clearTimeout(timer);
                        throw err;
                    }),
                    timeoutPromise
                ]);
                if (res)
                    return res;
            }
            catch (err) {
                console.warn(`[LyricsPipeline] ${stageName} attempt ${attempt + 1} failed: ${err.message}`);
            }
            attempt++;
            if (attempt <= maxRetries) {
                await new Promise(r => setTimeout(r, 400 * attempt));
            }
        }
        return null;
    }
    /**
     * TASK 4: 4-Stage Lyrics Pipeline (strict priority order, stop at first success)
     * Stage 1: Word-by-word sync (RapidAPI word-level, lrc.red) -> granularity: 'word'
     * Stage 2: Line-by-line synced (LRC) -> granularity: 'line'
     * Stage 3: Plain lyrics from JioSaavn + Deepgram fuzzy-match alignment (score >= 0.6) -> granularity: 'word'
     * Stage 4: Deepgram STT full transcription (auto-generated) -> granularity: 'word'
     */
    static async getSyncedLyrics(title, artist, audioUrl, plainLyrics, duration, youtubeUrl, trackId, requestedLang, albumName) {
        const songLang = (requestedLang && requestedLang !== 'other' && requestedLang !== 'universal')
            ? requestedLang.toLowerCase().trim()
            : await this.detectSongLanguage(title, artist, plainLyrics);
        const cacheKey = (trackId ? `${trackId}:${songLang}` : `${artist}:${title}:${songLang}:${duration || 0}`).toLowerCase().trim();
        const cached = this.stagePipelineCache.get(cacheKey);
        if (cached && cached.expiresAt > Date.now()) {
            console.log(`[LyricsPipeline] Cache hit for "${title}" (${cached.result.source}, granularity: ${cached.result.granularity}, lang: ${songLang})`);
            return cached.result;
        }
        console.log(`[LyricsPipeline] Starting 4-stage pipeline for "${title}" by "${artist}" (lang: ${songLang}, album: ${albumName || 'none'})`);
        // Check if pre-formatted LRC exists in input plainLyrics
        if (plainLyrics && /\[\d{2}:\d{2}/.test(plainLyrics)) {
            const { LyricsEnhancementService } = await Promise.resolve().then(() => __importStar(require('./lyrics-enhancement.service.js')));
            if (!LyricsEnhancementService.isLyricsLanguageMismatch(plainLyrics, songLang)) {
                const parsed = this.parseLRC(plainLyrics);
                if (parsed && parsed.length > 0) {
                    const hasWords = parsed.some(t => t.words && t.words.length > 0);
                    const res = {
                        syncedTokens: parsed,
                        rawLrc: plainLyrics,
                        plainLyrics,
                        source: 'LOCAL_LRC',
                        granularity: hasWords ? 'word' : 'line'
                    };
                    this.stagePipelineCache.set(cacheKey, { result: res, expiresAt: Date.now() + 1000 * 60 * 60 * 24 });
                    return res;
                }
            }
        }
        // =========================================================================
        // STAGE 1: Word-by-word sync (RapidAPI word-level lyrics, lrc.red)
        // =========================================================================
        console.log(`[LyricsPipeline] === STAGE 1: Word-by-word sync ===`);
        const stage1Result = await this.withStageTimeout(async () => {
            const { LyricsEnhancementService } = await Promise.resolve().then(() => __importStar(require('./lyrics-enhancement.service.js')));
            // 1.1 lrc.red (Apple Music syllable/word-by-word sync)
            const lrcRedRes = await LyricsEnhancementService.fetchLrcRed(title, artist, undefined, songLang);
            if (lrcRedRes && lrcRedRes.lyrics && !LyricsEnhancementService.isLyricsLanguageMismatch(lrcRedRes.lyrics, songLang)) {
                const parsed = this.parseLRC(lrcRedRes.lyrics);
                const hasWords = parsed.some(t => t.words && t.words.length > 0);
                if (hasWords) {
                    console.log(`[LyricsPipeline] Stage 1 SUCCESS via lrc.red (word-by-word sync)!`);
                    return {
                        syncedTokens: parsed,
                        rawLrc: lrcRedRes.lyrics,
                        plainLyrics: lrcRedRes.lyrics,
                        source: 'rapidapi_word_sync',
                        granularity: 'word'
                    };
                }
            }
            // 1.2 RapidAPI Spotify / Apple word-level sync
            const spotifyRes = await LyricsEnhancementService.fetchSpotifyRapidApiLyrics(title, artist, songLang, albumName);
            if (spotifyRes && spotifyRes.lyrics && !LyricsEnhancementService.isLyricsLanguageMismatch(spotifyRes.lyrics, songLang)) {
                const parsed = this.parseLRC(spotifyRes.lyrics);
                const hasWords = parsed.some(t => t.words && t.words.length > 0);
                if (hasWords) {
                    console.log(`[LyricsPipeline] Stage 1 SUCCESS via RapidAPI Spotify (word-by-word sync)!`);
                    return {
                        syncedTokens: parsed,
                        rawLrc: spotifyRes.lyrics,
                        plainLyrics: spotifyRes.lyrics,
                        source: 'rapidapi_word_sync',
                        granularity: 'word'
                    };
                }
            }
            return null;
        }, 'Stage 1 (Word-by-word)', 8000);
        if (stage1Result) {
            this.stagePipelineCache.set(cacheKey, { result: stage1Result, expiresAt: Date.now() + 1000 * 60 * 60 * 24 });
            return stage1Result;
        }
        // =========================================================================
        // STAGE 2: Line-by-line synced (LRC) from any available source
        // =========================================================================
        console.log(`[LyricsPipeline] === STAGE 2: Line-by-line synced LRC ===`);
        const stage2Result = await this.withStageTimeout(async () => {
            const { LyricsEnhancementService } = await Promise.resolve().then(() => __importStar(require('./lyrics-enhancement.service.js')));
            // 2.1 LRCLIB (Line-by-line synced)
            const lrclibRes = await LyricsEnhancementService.fetchLRCLib(title, artist, duration, songLang);
            if (lrclibRes && lrclibRes.isSynced && lrclibRes.lyrics && !LyricsEnhancementService.isLyricsLanguageMismatch(lrclibRes.lyrics, songLang)) {
                const parsed = this.parseLRC(lrclibRes.lyrics);
                if (parsed.length > 0) {
                    console.log(`[LyricsPipeline] Stage 2 SUCCESS via LRCLIB (line-by-line synced)!`);
                    return {
                        syncedTokens: parsed,
                        rawLrc: lrclibRes.lyrics,
                        plainLyrics: lrclibRes.lyrics,
                        source: 'lrclib_line_sync',
                        granularity: 'line'
                    };
                }
            }
            // 2.2 Musixmatch / Spotify RapidAPI (Line-by-line fallback)
            const spotifyLineRes = await LyricsEnhancementService.fetchSpotifyRapidApiLyrics(title, artist, songLang, albumName);
            if (spotifyLineRes && spotifyLineRes.isSynced && spotifyLineRes.lyrics && !LyricsEnhancementService.isLyricsLanguageMismatch(spotifyLineRes.lyrics, songLang)) {
                const parsed = this.parseLRC(spotifyLineRes.lyrics);
                if (parsed.length > 0) {
                    console.log(`[LyricsPipeline] Stage 2 SUCCESS via Spotify RapidAPI (line-by-line synced)!`);
                    return {
                        syncedTokens: parsed,
                        rawLrc: spotifyLineRes.lyrics,
                        plainLyrics: spotifyLineRes.lyrics,
                        source: 'spotify_line_sync',
                        granularity: 'line'
                    };
                }
            }
            // 2.3 YouTube Subtitles (LRC)
            const targetYt = youtubeUrl || (audioUrl?.includes('youtube') ? audioUrl : undefined);
            const ytSynced = await this.fetchYouTubeSubtitles(title, artist, targetYt, duration, songLang);
            if (ytSynced && ytSynced.syncedTokens?.length > 0) {
                console.log(`[LyricsPipeline] Stage 2 SUCCESS via YouTube Subtitles (line-by-line synced)!`);
                return {
                    syncedTokens: ytSynced.syncedTokens,
                    rawLrc: ytSynced.rawLrc,
                    plainLyrics: ytSynced.syncedTokens.map(t => t.text).join('\n'),
                    source: 'youtube_subtitle_sync',
                    granularity: 'line'
                };
            }
            return null;
        }, 'Stage 2 (Line-by-line)', 8000);
        if (stage2Result) {
            this.stagePipelineCache.set(cacheKey, { result: stage2Result, expiresAt: Date.now() + 1000 * 60 * 60 * 24 });
            return stage2Result;
        }
        // Resolve clean audio URL if not provided (needed for Stage 3 & Stage 4)
        let resolvedAudioUrl = audioUrl;
        if (!resolvedAudioUrl || resolvedAudioUrl.includes('audio-ssl') || resolvedAudioUrl.includes('mzstatic')) {
            try {
                const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('./clean-cdn-audio.service.js')));
                const cdnAudio = await CleanCdnAudioService.resolveAudio({
                    title,
                    primaryArtist: artist,
                    duration
                });
                if (cdnAudio?.url) {
                    resolvedAudioUrl = cdnAudio.url;
                }
            }
            catch { }
        }
        // =========================================================================
        // STAGE 3: Plain lyrics from JioSaavn + Deepgram fuzzy-match alignment
        // Validate alignment score >= 0.6; if < 0.6, return clean authentic lines!
        // =========================================================================
        console.log(`[LyricsPipeline] === STAGE 3: JioSaavn Plain Lyrics + Alignment ===`);
        const stage3Result = await this.withStageTimeout(async () => {
            const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('./clean-cdn-audio.service.js')));
            const { DeepgramLyricsService } = await Promise.resolve().then(() => __importStar(require('./deepgram-lyrics.service.js')));
            const { LyricsEnhancementService } = await Promise.resolve().then(() => __importStar(require('./lyrics-enhancement.service.js')));
            let saavnLyrics = plainLyrics;
            if (!saavnLyrics) {
                saavnLyrics = (await CleanCdnAudioService.resolveLyrics(title, artist, songLang, albumName)) || undefined;
            }
            if (saavnLyrics && LyricsEnhancementService.isLyricsLanguageMismatch(saavnLyrics, songLang)) {
                console.log(`[LyricsPipeline] Stage 3: Discarded plain lyrics - language mismatch with "${songLang}".`);
                saavnLyrics = undefined;
            }
            if (!saavnLyrics || saavnLyrics.trim().length < 20) {
                console.log(`[LyricsPipeline] Stage 3: No plain lyrics found in JioSaavn for "${title}".`);
                return null;
            }
            console.log(`[LyricsPipeline] Stage 3: Found authentic JioSaavn lyrics (${saavnLyrics.length} chars). Aligning with Deepgram...`);
            if (resolvedAudioUrl && DeepgramLyricsService.isAvailable()) {
                const dgAligned = await DeepgramLyricsService.alignPlainLyricsWithAudio(resolvedAudioUrl, saavnLyrics, {
                    duration,
                    songLang,
                    tryVocals: false,
                    minMatchScore: 0.6
                });
                if (dgAligned && dgAligned.syncedTokens && dgAligned.syncedTokens.length > 0) {
                    console.log(`[LyricsPipeline] Stage 3 SUCCESS: JioSaavn lyrics validated and aligned with Deepgram word timestamps!`);
                    return {
                        syncedTokens: dgAligned.syncedTokens,
                        rawLrc: dgAligned.rawLrc,
                        plainLyrics: saavnLyrics,
                        source: 'jiosaavn_deepgram_aligned',
                        granularity: 'word'
                    };
                }
            }
            // Fallback: Return authentic JioSaavn plain lyrics formatted as synced line tokens
            console.log(`[LyricsPipeline] Stage 3 Fallback: Returning authentic JioSaavn plain lyrics (${saavnLyrics.length} chars)`);
            const lines = saavnLyrics.split('\n').map(l => l.trim()).filter(l => l.length > 0);
            const step = duration && duration > 10 ? (duration - 5) / Math.max(lines.length, 1) : 4;
            const tokens = lines.map((text, idx) => ({
                time: parseFloat((idx * step).toFixed(2)),
                endTime: parseFloat(((idx + 1) * step).toFixed(2)),
                text
            }));
            return {
                syncedTokens: tokens,
                rawLrc: tokens.map(t => {
                    const m = Math.floor(t.time / 60).toString().padStart(2, '0');
                    const s = (t.time % 60).toFixed(2).padStart(5, '0');
                    return `[${m}:${s}] ${t.text}`;
                }).join('\n'),
                plainLyrics: saavnLyrics,
                source: 'jiosaavn_official',
                granularity: 'line'
            };
        }, 'Stage 3 (JioSaavn + Deepgram)', 8000);
        if (stage3Result) {
            this.stagePipelineCache.set(cacheKey, { result: stage3Result, expiresAt: Date.now() + 1000 * 60 * 60 * 24 });
            return stage3Result;
        }
        // =========================================================================
        // STAGE 4: No lyrics found anywhere -> Deepgram full transcription (auto-generated)
        // =========================================================================
        console.log(`[LyricsPipeline] === STAGE 4: Deepgram STT Full Transcription ===`);
        const stage4Result = await this.withStageTimeout(async () => {
            if (!resolvedAudioUrl)
                return null;
            const { DeepgramLyricsService } = await Promise.resolve().then(() => __importStar(require('./deepgram-lyrics.service.js')));
            if (!DeepgramLyricsService.isAvailable())
                return null;
            console.log(`[LyricsPipeline] Stage 4: Transcribing audio directly via Deepgram Nova-3/Nova-2...`);
            const dgStt = await DeepgramLyricsService.generateLyricsFromSong(resolvedAudioUrl, {
                songLang,
                tryVocals: false,
                duration
            });
            if (dgStt && dgStt.syncedTokens && dgStt.syncedTokens.length > 0) {
                console.log(`[LyricsPipeline] Stage 4 SUCCESS: Generated ${dgStt.syncedTokens.length} lines via Deepgram STT!`);
                return {
                    syncedTokens: dgStt.syncedTokens,
                    rawLrc: dgStt.rawLrc,
                    plainLyrics: dgStt.plainLyrics,
                    source: 'deepgram_auto_generated',
                    granularity: 'word',
                    autoGenerated: true
                };
            }
            return {
                syncedTokens: [{ time: 0, text: '• • •', isInterlude: true }],
                rawLrc: '[00:00.00] • • •',
                plainLyrics: 'Instrumental',
                source: 'INSTRUMENTAL',
                granularity: 'line',
                autoGenerated: true
            };
        }, 'Stage 4 (Deepgram STT)', 8000);
        if (stage4Result) {
            this.stagePipelineCache.set(cacheKey, { result: stage4Result, expiresAt: Date.now() + 1000 * 60 * 60 * 24 });
            return stage4Result;
        }
        return null;
    }
    /**
     * Fallback Handling - distribute timestamps proportionately across song duration.
     */
    static generateFallbackAlignment(lyrics, duration) {
        const cleanedLyrics = this.cleanLyricsText(lyrics);
        const lines = cleanedLyrics
            .split('\n')
            .map(l => l.trim())
            .filter(l => l.length > 0 && !l.startsWith('['));
        if (lines.length === 0)
            return [];
        const activeDuration = (duration || 180) - 10;
        const interval = activeDuration / lines.length;
        let currentTime = 4.0;
        return lines.map(text => {
            const entry = { time: currentTime, text };
            currentTime += interval;
            return entry;
        });
    }
    /**
     * Detects the language of a song based on title, artist, and optionally the lyrics text.
     */
    static async detectSongLanguage(title, artistName, lyricsText) {
        const lowTitle = title.toLowerCase();
        const lowArtist = artistName.toLowerCase();
        // Fast heuristics for Tamil music directors / singers / bands
        const tamilKeywords = [
            'anirudh', 'ar rahman', 'rahman', 'ilayaraja', 'yuvan', 'sid sriram', 'harris jayaraj',
            'g.v. prakash', 'gv prakash', 'santhosh narayanan', 'vijay antony', 'dhibu ninan thomas',
            'imman', 'deva', 'hiphop tamizha', 'vidyasagar', 'kartik', 'spb', 's. p. balasubrahmanyam',
            'chinmayi', 'shreya ghoshal', 'hariharan', 'unni krishnan', 'srinivas', 'shweta mohan',
            'pradeep kumar', 'karthik', 'dhanush', 'g. v. prakash', 'sathyaprakash', 'sidharth'
        ];
        const isTamilArtist = tamilKeywords.some(tk => lowArtist.includes(tk));
        if (isTamilArtist) {
            console.log(`[LyricsSync/Language] Detected Tamil language by artist heuristics for "${title}"`);
            return 'tamil';
        }
        // If lyrics text contains Tamil script, it is Tamil
        if (lyricsText && /[\u0b80-\u0bff]/.test(lyricsText)) {
            console.log(`[LyricsSync/Language] Detected Tamil language by Tamil script characters`);
            return 'tamil';
        }
        // Fallback to LLM query for smart detection
        try {
            const prompt = `Task: Classify the language of the song "${title}" by artist "${artistName}".
            Return exactly one of the following words in lowercase: "english", "tamil", or "other". Do not write anything else.`;
            const response = await ai_lyrics_service_1.AILyricsService.queryLLM(prompt);
            const cleanRes = response?.trim().toLowerCase();
            if (cleanRes === 'english' || cleanRes === 'tamil' || cleanRes === 'other') {
                console.log(`[LyricsSync/Language] LLM classified "${title}" as: ${cleanRes}`);
                return cleanRes;
            }
        }
        catch (err) {
            console.warn(`[LyricsSync/Language] LLM classification failed:`, err.message);
        }
        return 'english'; // Default fallback
    }
    /**
     * Helper to detect the language of the lyrics text itself
     */
    static detectLyricsTextLanguage(text) {
        if (!text)
            return 'other';
        // Tamil unicode characters check
        if (/[\u0b80-\u0bff]/.test(text)) {
            return 'tamil';
        }
        const lowText = text.toLowerCase();
        // Turkish specific words/particles
        const turkishIndicators = [' ve ', ' bir ', ' için ', ' değil ', ' daha ', ' ama ', ' çok ', ' ç ', ' ş ', ' ğ ', ' ı ', ' ö ', ' ü '];
        let trCount = 0;
        for (const ind of turkishIndicators) {
            if (lowText.includes(ind))
                trCount++;
        }
        if (trCount >= 3)
            return 'turkish';
        // Spanish specific words/particles
        const spanishIndicators = [' que ', ' los ', ' con ', ' para ', ' por ', ' una ', ' del ', ' como '];
        let esCount = 0;
        for (const ind of spanishIndicators) {
            if (lowText.includes(ind))
                esCount++;
        }
        if (esCount >= 3)
            return 'spanish';
        // French specific words/particles
        const frenchIndicators = [' que ', ' les ', ' avec ', ' pour ', ' par ', ' une ', ' des ', ' comme ', ' dans '];
        let frCount = 0;
        for (const ind of frenchIndicators) {
            if (lowText.includes(ind))
                frCount++;
        }
        if (frCount >= 3)
            return 'french';
        // English specific words/particles
        const englishIndicators = [' the ', ' and ', ' you ', ' that ', ' was ', ' for ', ' on ', ' are ', ' with ', ' to '];
        let enCount = 0;
        for (const ind of englishIndicators) {
            if (lowText.includes(ind))
                enCount++;
        }
        if (enCount >= 2)
            return 'english';
        return 'other';
    }
    /**
     * Call the local Python forced aligner script.
     */
    static async alignWithLocalPython(audioUrl, plainLyrics, songLang) {
        const tempDir = os_1.default.tmpdir();
        const fileId = `local-align-${Date.now()}-${Math.floor(Math.random() * 10000)}`;
        const tempAudioPath = path_1.default.join(tempDir, `${fileId}.mp3`);
        const tempLyricsPath = path_1.default.join(tempDir, `${fileId}.txt`);
        try {
            console.log(`[LyricsSync/Local] Downloading audio for local alignment: ${audioUrl.slice(0, 80)}...`);
            const response = await (0, axios_1.default)({
                method: 'get',
                url: audioUrl,
                responseType: 'stream',
                timeout: 30000,
            });
            const writer = fs_1.default.createWriteStream(tempAudioPath);
            response.data.pipe(writer);
            await new Promise((resolve, reject) => {
                writer.on('finish', resolve);
                writer.on('error', reject);
            });
            console.log(`[LyricsSync/Local] Writing lyrics to temporary file...`);
            fs_1.default.writeFileSync(tempLyricsPath, plainLyrics, 'utf-8');
            const { safeExecFile } = await Promise.resolve().then(() => __importStar(require('../utils/security.js')));
            const alignerPath = path_1.default.join(process.cwd(), 'aligner.py');
            const langCode = songLang === 'tamil' ? 'ta-IN' : 'en-US';
            console.log(`[LyricsSync/Local] Spawning Python aligner safely: python ${alignerPath} ${tempAudioPath} ${tempLyricsPath} ${langCode}`);
            const { stdout } = await safeExecFile('python', [alignerPath, tempAudioPath, tempLyricsPath, langCode]);
            const alignedData = JSON.parse(stdout);
            if (alignedData && Array.isArray(alignedData) && alignedData.length > 0) {
                if (alignedData[0].error) {
                    console.warn(`[LyricsSync/Local] Aligner script returned error:`, alignedData[0].error);
                    return null;
                }
                const syncedTokens = alignedData.map((item) => ({
                    time: Number(item.time) || 0,
                    text: String(item.text).trim()
                }));
                const rawLrc = syncedTokens.map(line => {
                    const m = Math.floor(line.time / 60);
                    const s = Math.floor(line.time % 60);
                    const ms = Math.floor((line.time % 1) * 100);
                    return `[${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}.${String(ms).padStart(2, '0')}] ${line.text}`;
                }).join('\n');
                console.log(`[LyricsSync/Local] Successfully aligned ${syncedTokens.length} lines locally!`);
                return { syncedTokens, rawLrc };
            }
        }
        catch (err) {
            console.warn(`[LyricsSync/Local] Local alignment failed:`, err.message);
        }
        finally {
            // Cleanup temp files
            try {
                if (fs_1.default.existsSync(tempAudioPath))
                    fs_1.default.unlinkSync(tempAudioPath);
                if (fs_1.default.existsSync(tempLyricsPath))
                    fs_1.default.unlinkSync(tempLyricsPath);
            }
            catch { }
        }
        return null;
    }
}
exports.LyricsSyncService = LyricsSyncService;
