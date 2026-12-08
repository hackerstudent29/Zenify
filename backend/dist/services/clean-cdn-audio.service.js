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
exports.CleanCdnAudioService = void 0;
const axios_1 = __importDefault(require("axios"));
const security_1 = require("../utils/security");
// @ts-ignore
const des_js_1 = __importDefault(require("des.js"));
const SAAVN_RANK_NOISE = /\b(cover|karaoke|tribute|instrumental|remix|live|acoustic|slowed|reverb|sped up|nightcore|lofi|8d|piano version|originally performed|unplugged|mashup)\b/i;
const normSaavn = (s = '') => s.toLowerCase().normalize('NFKD').replace(/[\u0300-\u036f]/g, '')
    .replace(/\(.*?\)|\[.*?\]/g, ' ')
    .replace(/[^a-z0-9\u0900-\u0D7F\s]/g, ' ')
    .replace(/\s+/g, ' ').trim();
const cdnQueryCache = new Map();
const CDN_HARD_REJECT_TERMS = [
    'cover', 'covers', 'cover version', 'acoustic cover', 'guitar cover', 'piano cover',
    'drum cover', 'fingerstyle', 'fan made', 'tribute', 'parody', 'reaction',
    'instrumental', 'instrumentals', 'instrumental version', 'backing track', 'minus one',
    'karaoke', 'karaoke version', 'sing along', 'sing-along',
    'guitar', 'piano', 'violin', 'flute', 'sax', 'saxophone', 'harp', 'cello', 'drums', 'accordion', 'tabla', 'sitar',
    'in the style of', 'originally performed', 'originally by', 'soundalike',
    'slowed', 'reverb', 'sped up', 'speed up', 'nightcore', '8d', 'lofi', 'lo-fi', 'chillhop',
    'dialogue', 'scene', 'trailer', 'teaser', 'sound effect', 'ringtone', 'bgm clip',
    'ai cover', 'ai covers', 'ai version', 'ai generated', 'ai song', 'ai vocals', 'ai voice', 'ai music',
    'suno', 'suno ai', 'suno.ai', 'udio', 'udio ai', 'voicify', 'rvc model', 'diff-svc', 'synthetic voice'
];
class CleanCdnAudioService {
    /**
     * Strict multi-stage artist name matcher.
     * Prevents false positives where different artists share common words (e.g. John Mayer vs Elton John)
     * and stops popular songs with identical titles from hijacking indie/regional tracks.
     */
    static isArtistMatch(targetArtist, candidateArtists) {
        if (!targetArtist)
            return { match: true, score: 0.5 };
        const candStr = Array.isArray(candidateArtists) ? candidateArtists.join(', ') : (candidateArtists || '');
        if (!candStr)
            return { match: false, score: 0 };
        const normalize = (s) => s.toLowerCase()
            .normalize('NFKD').replace(/[\u0300-\u036f]/g, '')
            .replace(/\(.*?\)|\[.*?\]/g, ' ')
            .replace(/\b(feat|ft|featuring|with|prod|produced by|presents|presents by|lyrics|music|composer|singer|singers)\b\.?/gi, ' ')
            .replace(/[^a-z0-9\u0900-\u0D7F\s]/g, ' ')
            .replace(/\s+/g, ' ').trim();
        const tNorm = normalize(targetArtist);
        const cNorm = normalize(candStr);
        if (!cNorm)
            return { match: false, score: 0 };
        // 1. Exact or whole string word-boundary match
        if (tNorm === cNorm)
            return { match: true, score: 1.0 };
        const tEsc = tNorm.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
        const cEsc = cNorm.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
        if (new RegExp(`\\b${tEsc}\\b`, 'i').test(cNorm))
            return { match: true, score: 0.95 };
        if (new RegExp(`\\b${cEsc}\\b`, 'i').test(tNorm))
            return { match: true, score: 0.95 };
        // 2. Token overlap analysis
        const stopWords = new Set(['the', 'and', 'or', 'a', 'an', 'of', 'in', 'by', 'for', 'to', 'at', 'on', 'with', 'dj', 'band', 'boys', 'music', 'official', 'records', 'single', 'album', 'audio', 'video']);
        const tTokens = tNorm.split(/\s+/).filter(t => t.length >= 2 && !stopWords.has(t));
        const cTokens = cNorm.split(/\s+/).filter(t => t.length >= 2 && !stopWords.has(t));
        if (tTokens.length === 0)
            return { match: false, score: 0 };
        let matched = 0;
        for (const tt of tTokens) {
            if (cTokens.some(ct => ct === tt || (ct.length > 3 && (ct.startsWith(tt) || tt.startsWith(ct))))) {
                matched++;
            }
        }
        const ratio = matched / tTokens.length;
        // Single-token target (e.g. "Gengee", "Anirudh", "Adele"):
        if (tTokens.length === 1) {
            const isMatch = matched === 1;
            return { match: isMatch, score: isMatch ? 0.9 : 0 };
        }
        // Distinctive single candidate token matching target (e.g. "Anirudh" matching "Anirudh Ravichander")
        if (cTokens.length === 1 && matched === 1 && cTokens[0].length >= 4) {
            return { match: true, score: 0.85 };
        }
        // Two-word names divergence check (e.g. "John Mayer" vs "Elton John" -> reject!)
        if (tTokens.length === 2 && cTokens.length === 2) {
            const isMatch = matched === 2;
            return { match: isMatch, score: isMatch ? 1.0 : 0 };
        }
        const isMatch = ratio >= 0.5;
        return { match: isMatch, score: isMatch ? ratio : 0 };
    }
    /**
     * Directly resolves a JioSaavn song to a high-speed direct 320kbps CDN stream using its canonical ID or perma_url token.
     * Guarantees 100% exact song matching without search ambiguity or title collision.
     */
    static async resolveById(songIdOrToken) {
        if (!songIdOrToken || typeof songIdOrToken !== 'string')
            return null;
        const cleanId = songIdOrToken.replace(/^saavn-/, '').trim();
        if (!cleanId)
            return null;
        const cacheKey = `id:::${cleanId}`.toLowerCase();
        const cached = cdnQueryCache.get(cacheKey);
        if (cached && cached.expiresAt > Date.now()) {
            return cached.result;
        }
        const cdnHeaders = {
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
            'Accept': 'application/json, text/plain, */*',
            'Referer': 'https://www.jiosaavn.com/',
        };
        try {
            let songData = null;
            // 1. Try song.getDetails (works for alphanumeric JioSaavn pids)
            const detRes = await axios_1.default.get('https://www.jiosaavn.com/api.php', {
                params: {
                    __call: 'song.getDetails',
                    pids: cleanId,
                    _format: 'json',
                    _marker: '0',
                    api_version: '4'
                },
                headers: cdnHeaders,
                timeout: 3500
            }).catch(() => null);
            songData = detRes?.data?.songs?.[0] || detRes?.data?.[cleanId];
            // 2. Fallback to webapi.get if cleanId was a perma token
            if (!songData?.encrypted_media_url && !songData?.more_info?.encrypted_media_url) {
                const webRes = await axios_1.default.get('https://www.jiosaavn.com/api.php', {
                    params: {
                        __call: 'webapi.get',
                        token: cleanId,
                        type: 'song',
                        _format: 'json',
                        _marker: '0',
                        ctx: 'web6dot0'
                    },
                    headers: cdnHeaders,
                    timeout: 3500
                }).catch(() => null);
                songData = webRes?.data?.songs?.[0] || webRes?.data;
            }
            const encUrl = songData?.encrypted_media_url || songData?.more_info?.encrypted_media_url;
            if (!encUrl) {
                cdnQueryCache.set(cacheKey, { result: null, expiresAt: Date.now() + 60 * 1000 });
                return null;
            }
            const directCdnUrl = this.decryptSaavnMediaUrl(encUrl, '320') || this.decryptSaavnMediaUrl(encUrl, '160');
            if (!directCdnUrl || !(0, security_1.isSafePublicUrl)(directCdnUrl)) {
                cdnQueryCache.set(cacheKey, { result: null, expiresAt: Date.now() + 60 * 1000 });
                return null;
            }
            const title = (songData.song || songData.title || '').trim();
            const artistMapList = [
                ...(songData.more_info?.artistMap?.primary_artists?.map((a) => a.name) || []),
                ...(songData.more_info?.artistMap?.artists?.map((a) => a.name) || []),
                ...(songData.more_info?.music && typeof songData.more_info.music === 'string' ? [songData.more_info.music] : []),
                ...(songData.primary_artists && songData.primary_artists !== 'None' ? [songData.primary_artists] : []),
                ...(songData.singers && songData.singers !== 'None' ? [songData.singers] : []),
            ].filter(Boolean);
            const dedupedArtists = Array.from(new Set(artistMapList.map(a => a.trim())));
            const artist = dedupedArtists.length > 0 ? dedupedArtists.join(', ') : (songData.more_info?.singers || 'Unknown Artist');
            const album = (songData.album || songData.more_info?.album || 'Single').replace(/&quot;/g, '"').replace(/&#039;/g, "'").replace(/&amp;/g, '&').trim();
            const cover = (songData.image || songData.more_info?.image || '').replace('150x150', '500x500').replace('50x50', '500x500');
            const dur = parseInt(songData.duration || songData.more_info?.duration, 10) || 0;
            const plays = parseInt(songData.play_count || songData.more_info?.play_count || '0', 10);
            console.log(`[CleanCdnAudio] Direct ID match (320k): "${title}" by "${artist}" (ID: ${cleanId})`);
            const result = {
                url: directCdnUrl,
                duration: dur,
                title,
                artist,
                album,
                albumId: songData.albumid || songData.album_id || songData.more_info?.album_id,
                coverUrl: cover,
                playCount: plays,
                trackId: songData.id || cleanId,
                bitrate: '320kbps',
                source: 'saavn_direct_cdn'
            };
            cdnQueryCache.set(cacheKey, { result, expiresAt: Date.now() + 6 * 60 * 60 * 1000 });
            return result;
        }
        catch (err) {
            console.warn(`[CleanCdnAudio] resolveById error for "${cleanId}": ${err.message}`);
            return null;
        }
    }
    static decryptSaavnMediaUrl(encBase64, quality = '160') {
        try {
            if (!encBase64 || typeof encBase64 !== 'string')
                return null;
            const key = Buffer.from('38346591');
            const cipher = des_js_1.default.DES.create({ type: 'decrypt', key: key });
            const raw = Buffer.from(encBase64.trim(), 'base64');
            if (raw.length === 0 || raw.length % 8 !== 0)
                return null;
            const out = [];
            for (let i = 0; i < raw.length; i += 8) {
                const chunk = raw.slice(i, i + 8);
                const dec = cipher.update(Array.from(chunk));
                out.push(...dec);
            }
            const pad = out[out.length - 1];
            const clean = (pad > 0 && pad <= 8) ? out.slice(0, out.length - pad) : out;
            let url = Buffer.from(clean).toString('utf8');
            if (!url.startsWith('http://') && !url.startsWith('https://'))
                return null;
            const targetQuality = `_${quality}.mp4`;
            if (url.endsWith('.mp4') || url.endsWith('.m4a')) {
                url = url.replace(/_[0-9]+(\.mp4|\.m4a)$/, targetQuality);
            }
            else {
                url = url.replace(/_[0-9]+$/, targetQuality);
            }
            return url;
        }
        catch {
            return null;
        }
    }
    /**

     * Resolves a song to a high-speed direct 320kbps CDN stream strictly adhering to Zenify verification protocols.

     * Rejects covers, instrumentals, guitar/piano solo versions, karaoke, language mismatches, and artist mismatches.

     */
    static async resolveAudio(queryOrOpts) {
        try {
            let detectedLang = undefined;
            const rawQueryStr = (typeof queryOrOpts === 'string' ? queryOrOpts : (queryOrOpts.title || '')).toLowerCase();
            if (rawQueryStr.includes('tamil') || rawQueryStr.includes('(ta)'))
                detectedLang = 'tamil';
            else if (rawQueryStr.includes('telugu') || rawQueryStr.includes('(te)'))
                detectedLang = 'telugu';
            else if (rawQueryStr.includes('hindi') || rawQueryStr.includes('(hi)'))
                detectedLang = 'hindi';
            else if (rawQueryStr.includes('kannada') || rawQueryStr.includes('(kn)'))
                detectedLang = 'kannada';
            else if (rawQueryStr.includes('malayalam') || rawQueryStr.includes('(ml)'))
                detectedLang = 'malayalam';
            else if (rawQueryStr.includes('punjabi') || rawQueryStr.includes('(pa)'))
                detectedLang = 'punjabi';
            // Step 0: If trackId is provided (or queryOrOpts is a saavn ID), resolve directly by canonical ID first (<150ms)
            const inputId = (typeof queryOrOpts === 'object' && queryOrOpts.trackId) ? queryOrOpts.trackId : (typeof queryOrOpts === 'string' && queryOrOpts.startsWith('saavn-') ? queryOrOpts : null);
            if (inputId) {
                const idResult = await this.resolveById(inputId);
                if (idResult?.url) {
                    const reqArtist = typeof queryOrOpts === 'object' ? queryOrOpts.primaryArtist : undefined;
                    if (!reqArtist || this.isArtistMatch(reqArtist, idResult.artist).match) {
                        return idResult;
                    }
                }
            }
            let opts;
            let rawQueryInput = '';
            if (typeof queryOrOpts === 'string') {
                if (!queryOrOpts || typeof queryOrOpts !== 'string')
                    return null;
                rawQueryInput = queryOrOpts;
                const cleanInput = queryOrOpts
                    .replace(/^ytsearch[0-9]*:/, '')
                    .replace(/https?:\/\/[^\s]+/g, '')
                    .replace(/\(Official Audio\)/i, '')
                    .replace(/\(Official Video\)/i, '')
                    .replace(/\(Lyric Video\)/i, '')
                    .replace(/\(.*?\)/g, '')
                    .replace(/\[.*?\]/g, '')
                    .split('|')[0]
                    .trim();
                if (cleanInput.includes(' - ')) {
                    const parts = cleanInput.split(' - ');
                    opts = { primaryArtist: parts[0].trim(), title: parts.slice(1).join(' - ').trim() };
                }
                else {
                    opts = { title: cleanInput };
                }
            }
            else {
                opts = queryOrOpts;
                rawQueryInput = `${opts.title || ''} ${opts.album || ''}`;
            }
            if (!opts.language && detectedLang) {
                opts.language = detectedLang;
            }
            const rawTitle = (opts.title || '').trim();
            if (!rawTitle)
                return null;
            const cleanT = rawTitle
                .toLowerCase()
                .replace(/\(.*?\)/g, '')
                .replace(/\[.*?\]/g, '')
                .replace(/[^\p{L}\p{N}\s]/gu, '')
                .replace(/\s+/g, ' ')
                .trim();
            const cleanA = (opts.primaryArtist || '')
                .toLowerCase()
                .split(/[,&/|]/)[0]
                .replace(/\s*feat\.?.*/i, '')
                .replace(/\s*ft\.?.*/i, '')
                .replace(/[^\p{L}\p{N}\s]/gu, '')
                .replace(/\s+/g, ' ')
                .trim();
            const cdnHeaders = {
                'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
                'Accept': 'application/json, text/plain, */*',
                'Accept-Language': 'en-US,en;q=0.9',
                'Referer': 'https://www.jiosaavn.com/',
                'X-Forwarded-For': '49.37.100.1',
                'Client-IP': '49.37.100.1',
                'X-Real-IP': '49.37.100.1',
                'CF-Connecting-IP': '49.37.100.1'
            };
            // Search with natural title + artist first (appending language artificially breaks searches for instrumentals/English titles)
            const searchQuery = (cleanA ? `${cleanA} ${cleanT}` : cleanT).slice(0, 120).trim();
            const queryAlt = (cleanA ? `${cleanT} ${cleanA}` : cleanT).slice(0, 120).trim();
            const cacheKey = `${cleanT}:::${cleanA}:::${opts.language || ''}`.toLowerCase();
            const cached = cdnQueryCache.get(cacheKey);
            if (cached && cached.expiresAt > Date.now()) {
                return cached.result;
            }
            console.log(`[CleanCdnAudio] Searching CDN candidate for: "${searchQuery}" (Req Lang: ${opts.language || 'any'}, Artist: ${cleanA || 'any'})`);
            // 1. Fetch mobile v4 API and web queries in parallel (bypasses datacenter geo-filtering for English/Global catalog)
            const [p1, p2, p3, autoRes] = await Promise.all([
                axios_1.default.get('https://www.jiosaavn.com/api.php', {
                    params: { __call: 'search.getResults', q: queryAlt, _format: 'json', api_version: '4', _marker: '0', p: '1', n: '40' },
                    headers: cdnHeaders,
                    timeout: 4000
                }).then(r => r.data?.results || []).catch(() => []),
                axios_1.default.get('https://www.jiosaavn.com/api.php', {
                    params: { __call: 'search.getResults', q: searchQuery, _format: 'json', api_version: '4', _marker: '0', p: '1', n: '40' },
                    headers: cdnHeaders,
                    timeout: 4000
                }).then(r => r.data?.results || []).catch(() => []),
                axios_1.default.get('https://www.jiosaavn.com/api.php', {
                    params: { __call: 'search.getResults', q: searchQuery, _format: 'json', p: '2', n: '40' },
                    headers: cdnHeaders,
                    timeout: 4000
                }).then(r => r.data?.results || []).catch(() => []),
                axios_1.default.get('https://www.jiosaavn.com/api.php', {
                    params: { __call: 'autocomplete.get', query: searchQuery, _format: 'json' },
                    headers: cdnHeaders,
                    timeout: 3000
                }).then(r => r.data?.songs?.data || []).catch(() => [])
            ]);
            const seenIds = new Set();
            const candidatesRaw = [];
            for (const r of [...p1, ...p2, ...p3, ...autoRes]) {
                const sid = r?.id || r?.perma_url;
                if (sid && !seenIds.has(sid)) {
                    seenIds.add(sid);
                    candidatesRaw.push(r);
                }
            }
            // Fallback search with language suffix only if zero candidates were found
            if (candidatesRaw.length === 0 && opts.language && !cleanT.includes(opts.language.toLowerCase())) {
                const langQuery = `${searchQuery} ${opts.language}`.slice(0, 120).trim();
                const langRes = await axios_1.default.get('https://www.jiosaavn.com/api.php', {
                    params: {
                        __call: 'search.getResults',
                        q: langQuery,
                        _format: 'json',
                        _marker: '0',
                        ctx: 'web6dot0',
                        p: '1',
                        n: '20'
                    },
                    headers: cdnHeaders,
                    timeout: 3500
                }).catch(() => null);
                if (langRes?.data?.results && Array.isArray(langRes.data.results)) {
                    for (const r of langRes.data.results) {
                        const sid = r?.id || r?.perma_url;
                        if (sid && !seenIds.has(sid)) {
                            seenIds.add(sid);
                            candidatesRaw.push(r);
                        }
                    }
                }
            }
            if (candidatesRaw.length === 0) {
                console.log(`[CleanCdnAudio] Zero CDN candidates found for: "${searchQuery}"`);
                cdnQueryCache.set(cacheKey, { result: null, expiresAt: Date.now() + 60 * 1000 });
                return null;
            }
            // 2. Rank Candidates: Exact title match first, covers/noise down, most-played (original) first
            const qNorm = normSaavn(cleanT);
            const noisyQuery = SAAVN_RANK_NOISE.test(rawTitle);
            const tierOf = (s) => {
                const t = normSaavn(s.song || s.title || '');
                if (t === qNorm)
                    return 0;
                if (t.startsWith(qNorm + ' '))
                    return 1;
                if (t.includes(qNorm))
                    return 2;
                return 3;
            };
            const candidates = candidatesRaw.map(s => {
                const titleStr = s.song || s.title || '';
                const albumStr = s.album || s.more_info?.album || '';
                return {
                    s,
                    tier: tierOf(s),
                    noisy: !noisyQuery && SAAVN_RANK_NOISE.test(`${titleStr} ${albumStr}`) ? 1 : 0,
                    plays: Number(s.play_count || s.more_info?.play_count || 0)
                };
            }).sort((a, b) => a.tier - b.tier ||
                a.noisy - b.noisy ||
                b.plays - a.plays).map(x => x.s);
            // 3. Filter & Resolve Candidates Against Strict Protocols
            for (const cand of candidates) {
                const candTitle = (cand.song || cand.title || '').trim();
                const candTitleLower = candTitle.toLowerCase();
                const candAlbum = (cand.album || cand.more_info?.album || 'Single').replace(/&quot;/g, '"').replace(/&#039;/g, "'").replace(/&amp;/g, '&').trim();
                const candDesc = (cand.description || '').toLowerCase();
                // Robust English artist resolution from artistMap (primary_artists/artists array) and music string
                const artistMapList = [
                    ...(cand.more_info?.artistMap?.primary_artists?.map((a) => a.name) || []),
                    ...(cand.more_info?.artistMap?.artists?.map((a) => a.name) || []),
                    ...(cand.more_info?.music && typeof cand.more_info.music === 'string' ? [cand.more_info.music] : []),
                    ...(cand.primary_artists && cand.primary_artists !== 'None' ? [cand.primary_artists] : []),
                    ...(cand.singers && cand.singers !== 'None' ? [cand.singers] : []),
                    ...(cand.more_info?.singers && cand.more_info.singers !== 'None' ? [cand.more_info.singers] : []),
                ].filter(Boolean);
                const rawArtists = Array.from(new Set(artistMapList.map(a => a.trim()))).join(', ') || (cand.music || '');
                const candArtists = rawArtists.replace(/&quot;/g, '"').replace(/&#039;/g, "'").replace(/&amp;/g, '&').trim();
                const candArtistsLower = candArtists.toLowerCase();
                const candLang = (cand.language || cand.more_info?.language || '').toLowerCase().trim();
                const candDur = parseInt(cand.duration || cand.more_info?.duration, 10) || 0;
                // Protocol Check 1: Hard Reject Terms (instrumentals, covers, guitar, piano, karaoke, etc.)
                let hasRejectTerm = false;
                for (const term of CDN_HARD_REJECT_TERMS) {
                    const isTargetRequestingTerm = rawTitle.toLowerCase().includes(term) ||
                        (opts.album && opts.album.toLowerCase().includes(term)) ||
                        rawQueryInput.toLowerCase().includes(term);
                    if (!isTargetRequestingTerm && (candTitleLower.includes(term) || candAlbum.toLowerCase().includes(term) || candDesc.includes(term))) {
                        hasRejectTerm = true;
                        break;
                    }
                }
                if (hasRejectTerm) {
                    continue; // Skip cover/instrumental/karaoke/guitar/remix
                }
                // Protocol Check 2: Language Matching
                if (opts.language) {
                    const reqLang = opts.language.toLowerCase().trim();
                    const isInst = candTitleLower.includes('instrumental') || rawTitle.toLowerCase().includes('instrumental') || rawQueryInput.toLowerCase().includes('instrumental');
                    if (candLang && candLang !== reqLang && candLang !== 'unknown' && candLang !== '' && !isInst) {
                        continue; // Skip conflicting language
                    }
                }
                // Protocol Check 3: Artist Matching (supports multi-token matching across English artistMap)
                if (cleanA && cleanA.length > 2) {
                    const cleanTokens = cleanA.split(/\s+/).filter(t => t.length > 2);
                    const artistMatch = candArtistsLower.includes(cleanA) ||
                        cleanA.includes(candArtistsLower) ||
                        candDesc.includes(cleanA) ||
                        candTitleLower.includes(cleanA) ||
                        (cleanTokens.length > 0 && cleanTokens.some(token => candArtistsLower.includes(token)));
                    if (!artistMatch) {
                        continue; // Skip wrong artist
                    }
                }
                // Protocol Check 4: Duration Matching (drift <= 15s or 8%)
                if (opts.duration && opts.duration > 0 && candDur > 0) {
                    const diff = Math.abs(candDur - opts.duration);
                    if (diff > 15 && (diff / opts.duration) > 0.08) {
                        continue; // Skip wrong track duration
                    }
                }
                // Protocol Check 5: Title Matching
                const candCleanT = candTitleLower.replace(/[^\p{L}\p{N}\s]/gu, '').replace(/\s+/g, ' ').trim();
                const isTitleMatch = candCleanT === cleanT ||
                    candCleanT.startsWith(cleanT) ||
                    candCleanT.includes(cleanT) ||
                    cleanT.includes(candCleanT);
                if (!isTitleMatch) {
                    continue; // Skip title mismatch
                }
                // Candidate PASSED ALL PROTOCOLS! Resolve full song details
                let songData = cand;
                let encUrl = cand.encrypted_media_url || cand.more_info?.encrypted_media_url;
                if (!encUrl && cand.id) {
                    try {
                        const detRes = await axios_1.default.get('https://www.jiosaavn.com/api.php', {
                            params: {
                                __call: 'song.getDetails',
                                pids: cand.id,
                                _format: 'json',
                                _marker: '0',
                                api_version: '4'
                            },
                            headers: cdnHeaders,
                            timeout: 3500
                        }).catch(() => null);
                        songData = detRes?.data?.songs?.[0] || detRes?.data?.[cand.id] || cand;
                        encUrl = songData?.encrypted_media_url || songData?.more_info?.encrypted_media_url;
                    }
                    catch { }
                }
                if (!encUrl && (cand.url || cand.perma_url)) {
                    const songUrl = cand.url || cand.perma_url;
                    const token = songUrl.split('/').pop();
                    if (token) {
                        const detRes = await axios_1.default.get('https://www.jiosaavn.com/api.php', {
                            params: {
                                __call: 'webapi.get',
                                token: token,
                                type: 'song',
                                _format: 'json',
                                _marker: '0',
                                ctx: 'web6dot0'
                            },
                            headers: { 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/122.0.0.0' },
                            timeout: 3000
                        }).catch(() => null);
                        songData = detRes?.data?.songs?.[0] || detRes?.data || cand;
                        encUrl = songData?.encrypted_media_url || songData?.more_info?.encrypted_media_url;
                    }
                }
                if (!encUrl)
                    continue;
                const directCdnUrl = this.decryptSaavnMediaUrl(encUrl, '320') || this.decryptSaavnMediaUrl(encUrl, '160');
                if (!directCdnUrl || !(0, security_1.isSafePublicUrl)(directCdnUrl))
                    continue;
                const finalArtist = candArtists || opts.primaryArtist || 'Unknown Artist';
                const finalAlbum = candAlbum || opts.album || 'Single';
                const finalCover = (cand.image || cand.more_info?.image || songData.image || '').replace('150x150', '500x500').replace('50x50', '500x500');
                const finalPlays = parseInt(cand.play_count || cand.more_info?.play_count || songData.play_count || '0', 10);
                console.log(`[CleanCdnAudio] Verified official CDN match (320k): "${candTitle}" by "${finalArtist}" (Album: "${finalAlbum}", Plays: ${finalPlays})`);
                const result = {
                    url: directCdnUrl,
                    duration: candDur || parseInt(songData.duration, 10) || 0,
                    title: candTitle,
                    artist: finalArtist,
                    album: finalAlbum,
                    albumId: cand.albumid || cand.album_id || cand.more_info?.album_id,
                    coverUrl: finalCover,
                    playCount: finalPlays,
                    trackId: cand.id,
                    bitrate: '320kbps',
                    source: 'saavn_direct_cdn'
                };
                cdnQueryCache.set(cacheKey, { result, expiresAt: Date.now() + 5 * 60 * 1000 });
                return result;
            }
            console.log(`[CleanCdnAudio] All ${candidates.length} candidates failed strict protocol validation.`);
            cdnQueryCache.set(cacheKey, { result: null, expiresAt: Date.now() + 60 * 1000 });
            return null;
        }
        catch (err) {
            console.warn(`[CleanCdnAudio] Resolution error: ${err.message}`);
            return null;
        }
    }
    /**

     * Retrieves official lyrics from JioSaavn by lyrics_id or song_id.

     */
    static async getLyrics(songIdOrLyricsId) {
        try {
            if (!songIdOrLyricsId)
                return null;
            const res = await axios_1.default.get('https://www.jiosaavn.com/api.php', {
                params: {
                    __call: 'lyrics.getLyrics',
                    lyrics_id: songIdOrLyricsId,
                    _format: 'json',
                    _marker: '0',
                    api_version: '4',
                    ctx: 'web6dot0'
                },
                headers: { 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/122.0.0.0' },
                timeout: 3500
            }).catch(() => null);
            const rawLyrics = res?.data?.lyrics;
            if (rawLyrics && typeof rawLyrics === 'string') {
                return rawLyrics
                    .replace(/<br\s*\/?>/gi, '\n')
                    .replace(/&quot;/g, '"')
                    .replace(/&#039;/g, "'")
                    .replace(/&amp;/g, '&')
                    .trim();
            }
            return null;
        }
        catch {
            return null;
        }
    }
    /**

     * Resolves official lyrics for a track by searching JioSaavn with language and album fidelity.

     */
    static async resolveLyrics(title, artist, language, album) {
        try {
            const cleanT = (title || '').replace(/\(.*?\)/g, '').replace(/\[.*?\]/g, '').trim();
            const cleanA = (artist || '').split(/[,&/|]/)[0].trim();
            const cleanAlbum = (album || '').replace(/\(.*?\)/g, '').replace(/\[.*?\]/g, '').trim();
            if (!cleanT)
                return null;
            const queries = [];
            if (language && language !== 'other') {
                if (cleanAlbum && cleanAlbum.toLowerCase() !== cleanT.toLowerCase()) {
                    queries.push(`${cleanT} ${cleanAlbum} ${language}`);
                }
                if (cleanA) {
                    queries.push(`${cleanA} ${cleanT} ${language}`);
                }
                queries.push(`${cleanT} ${language}`);
            }
            if (cleanAlbum && cleanAlbum.toLowerCase() !== cleanT.toLowerCase()) {
                queries.push(`${cleanT} ${cleanAlbum}`);
            }
            if (cleanA) {
                queries.push(`${cleanA} ${cleanT}`);
            }
            else {
                queries.push(cleanT);
            }
            const { LyricsEnhancementService } = await Promise.resolve().then(() => __importStar(require('./lyrics-enhancement.service.js')));
            const targetLang = language?.toLowerCase().trim();
            for (const q of queries) {
                const searchRes = await axios_1.default.get('https://www.jiosaavn.com/api.php', {
                    params: {
                        __call: 'search.getResults',
                        q,
                        p: 1,
                        n: 10,
                        _format: 'json',
                        _marker: '0',
                        api_version: '4',
                        ctx: 'web6dot0'
                    },
                    headers: { 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/122.0.0.0' },
                    timeout: 4000
                }).catch(() => null);
                const rawResults = searchRes?.data?.results || [];
                if (!Array.isArray(rawResults) || rawResults.length === 0)
                    continue;
                // Sort results: matching target language and album gets highest priority
                const sorted = [...rawResults].sort((a, b) => {
                    let scoreA = 0;
                    let scoreB = 0;
                    const langA = (a.language || '').toLowerCase();
                    const langB = (b.language || '').toLowerCase();
                    if (targetLang) {
                        if (langA === targetLang)
                            scoreA += 50;
                        if (langB === targetLang)
                            scoreB += 50;
                        if (langA && langA !== targetLang)
                            scoreA -= 50;
                        if (langB && langB !== targetLang)
                            scoreB -= 50;
                    }
                    if (cleanAlbum) {
                        const albA = (a.album || '').toLowerCase();
                        const albB = (b.album || '').toLowerCase();
                        if (albA.includes(cleanAlbum.toLowerCase()))
                            scoreA += 20;
                        if (albB.includes(cleanAlbum.toLowerCase()))
                            scoreB += 20;
                    }
                    if (a.has_lyrics === 'true' || a.has_lyrics === true)
                        scoreA += 10;
                    if (b.has_lyrics === 'true' || b.has_lyrics === true)
                        scoreB += 10;
                    return scoreB - scoreA;
                });
                for (const r of sorted) {
                    if (r?.id) {
                        // If target language is specified, skip results with explicit conflicting language tag
                        const candLang = (r.language || '').toLowerCase();
                        if (targetLang && candLang && candLang !== targetLang && candLang !== 'unknown') {
                            continue;
                        }
                        const lyrics = await this.getLyrics(r.id);
                        if (lyrics && lyrics.length > 20) {
                            if (targetLang && LyricsEnhancementService.isLyricsLanguageMismatch(lyrics, targetLang)) {
                                console.log(`[JioSaavnLyrics] Discarding result ${r.id} (${candLang}) due to language mismatch with "${targetLang}".`);
                                continue;
                            }
                            return lyrics;
                        }
                    }
                }
            }
            return null;
        }
        catch {
            return null;
        }
    }
    /**

     * Fetches detailed song metadata and decrypted 320kbps URL by song ID.

     */
    static async getSongDetails(songId) {
        try {
            if (!songId)
                return null;
            const res = await axios_1.default.get('https://www.jiosaavn.com/api.php', {
                params: {
                    __call: 'song.getDetails',
                    pids: songId,
                    _format: 'json',
                    _marker: '0',
                    api_version: '4',
                    ctx: 'web6dot0'
                },
                headers: { 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/122.0.0.0' },
                timeout: 4000
            }).catch(() => null);
            const song = res?.data?.songs?.[0] || res?.data?.[songId];
            if (!song)
                return null;
            const enc = song.encrypted_media_url || song.more_info?.encrypted_media_url;
            const audioUrl = enc ? this.decryptSaavnMediaUrl(enc) : null;
            return {
                ...song,
                audioUrl
            };
        }
        catch {
            return null;
        }
    }
}
exports.CleanCdnAudioService = CleanCdnAudioService;
