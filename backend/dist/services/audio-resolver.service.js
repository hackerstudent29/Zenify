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
Object.defineProperty(exports, "__esModule", { value: true });
exports.AudioResolverService = void 0;
exports.extractPureSongTitle = extractPureSongTitle;
const prisma_1 = require("../utils/prisma");
const external_metadata_service_js_1 = require("./external-metadata.service.js");
const HARD_REJECT_TERMS = [
    // Covers, Tributes, Parodies & Reactions
    'cover', 'covers', 'cover version', 'acoustic cover', 'guitar cover', 'piano cover',
    'drum cover', 'fingerstyle cover', 'fingerstyle', 'fan made', 'fan-made', 'tribute',
    'parody', 'reaction',
    // Instrumentals & Solo Instruments (guitar, piano, violin, flute, saxophone, etc.)
    'instrumental', 'instrumentals', 'instrumental version', 'backing track', 'minus one',
    'karaoke', 'karaoke version', 'sing along', 'sing-along', 'singalong',
    'guitar', 'guitars', 'acoustic guitar', 'electric guitar',
    'piano', 'pianos', 'piano tutorial', 'synthesizer', 'synth',
    'violin', 'violins', 'flute', 'flutes', 'sax', 'saxophone', 'saxophones',
    'harp', 'cello', 'drums', 'accordion', 'tabla', 'sitar', 'veena', 'bgm clip', 'bgm version',
    // Soundalikes & Other Singers
    'in the style of', 'originally performed by', 'originally by', 'as made famous by', 'soundalike',
    // Alternate Mixes / Distortions (unless original title explicitly requests it)
    'remix', 'remixes', 'reprise', 'slowed', 'reverb', 'slowed + reverb', 'slowed down',
    'sped up', 'speed up', 'speedup', 'nightcore', 'daycore', '8d', '8d audio',
    'unplugged', 'acoustic', 'lofi', 'lo-fi', 'chillhop', 'synthwave', 'mashup',
    // Video-Only / Non-Song Noise
    'dialogue', 'dialogues', 'punch dialogue', 'scene', 'scenes', 'climax',
    'trailer', 'teaser', 'official trailer', 'official teaser', 'glimpse', 'promo',
    'sound effect', 'sound effects', 'sfx', 'making of', 'behind the scenes', 'bts',
    'status', 'whatsapp status', 'short', 'shorts', 'ringtone',
    'full movie', 'comedy scene', 'short film', 'visualizer',
    // AI-Generated Music & Synthetic Voices
    'ai cover', 'ai covers', 'ai version', 'ai generated', 'ai song', 'ai songs',
    'ai vocals', 'ai voice', 'ai music', 'suno', 'suno ai', 'suno.ai', 'udio',
    'udio ai', 'udio.com', 'voicify', 'voicify.ai', 'rvc model', 'diff-svc',
    'covers ai', 'ai singer', 'ai model', 'synthetic voice', 'deepfake audio',
];
function extractPureSongTitle(title) {
    const match = (title || '').match(/^(.*?)\s*[-–]\s*(?:from|from the movie|ost)\s+["'“]?([^"'”]+)["'”]?/i) ||
        (title || '').match(/^(.*?)\s*[\(\[]\s*(?:from|from the movie|ost)\s+["'“]?([^"'”]+)["'”]?\s*[\)\]]/i);
    if (match) {
        return { coreTitle: match[1].trim(), movieOrContext: match[2].trim() };
    }
    return { coreTitle: (title || '').trim() };
}
function cleanTitle(str) {
    const { coreTitle } = extractPureSongTitle(str || '');
    return (coreTitle || '')
        .toLowerCase()
        .replace(/\(.*?\)/g, '')
        .replace(/\[.*?\]/g, '')
        .replace(/\{.*?\}/g, '')
        .replace(/[^\p{L}\p{N}\s]/gu, '')
        .replace(/\s+/g, ' ')
        .trim();
}
function cleanArtist(str) {
    return (str || '')
        .toLowerCase()
        .split(/[,&/|]/)[0]
        .replace(/\s*feat\.?\s*.*/i, '')
        .replace(/\s*ft\.?\s*.*/i, '')
        .trim();
}
class AudioResolverService {
    /**
     * Main Canonical Audio Resolver
     * Never picks a random cover. Validates via strict scoring.
     */
    static async resolveBestAudioSource(canonical, forceRefresh = false) {
        const rawTitle = canonical.title || '';
        const rawArtist = canonical.primaryArtist || '';
        const canonicalDur = canonical.duration && canonical.duration > 0 ? canonical.duration : undefined;
        // 0. Strict Language Detection & Normalization
        const titleAndAlbum = `${rawTitle} ${canonical.album || ''}`.toLowerCase();
        const knownLanguages = ['tamil', 'telugu', 'hindi', 'malayalam', 'kannada', 'punjabi', 'bengali', 'marathi', 'gujarati', 'spanish', 'korean', 'japanese', 'french'];
        let resolvedLanguage = canonical.language?.toLowerCase().trim();
        // Check explicit language tag in title or album first
        for (const l of knownLanguages) {
            const pat = new RegExp(`([\\[\\(\\-\\–\\|]\\s*${l}\\s*[\\]\\)\\-\\–\\|]|\\b${l}\\s*(version|audio|song|track)?\\b)`, 'i');
            if (pat.test(titleAndAlbum)) {
                resolvedLanguage = l;
                break;
            }
        }
        // Fallback: If language is missing or default english, resolve mother tongue / native language
        if (!resolvedLanguage || resolvedLanguage === 'english') {
            try {
                const { AILyricsService } = await Promise.resolve().then(() => __importStar(require('./ai-lyrics.service.js')));
                const detected = await AILyricsService.detectSongLanguageDetails({
                    title: rawTitle,
                    artist: rawArtist,
                    album: canonical.album
                });
                if (detected && detected.language && !detected.isEnglish) {
                    resolvedLanguage = detected.language.toLowerCase();
                }
            }
            catch (err) { }
        }
        canonical.language = resolvedLanguage || canonical.language || 'english';
        // 1. Resolve by exact catalog ID first
        let directVideoId = null;
        if (canonical.youtubeId && /^[a-zA-Z0-9_-]{11}$/.test(canonical.youtubeId)) {
            directVideoId = canonical.youtubeId;
        }
        else if (canonical.videoId && /^[a-zA-Z0-9_-]{11}$/.test(canonical.videoId)) {
            directVideoId = canonical.videoId;
        }
        else if (canonical.id && canonical.id.startsWith('yt-')) {
            const parsed = canonical.id.replace('yt-', '').trim();
            if (/^[a-zA-Z0-9_-]{11}$/.test(parsed))
                directVideoId = parsed;
        }
        if (directVideoId && !forceRefresh) {
            const watchUrl = `https://www.youtube.com/watch?v=${directVideoId}`;
            const streamUrl = `/api/utils/stream-youtube?url=${encodeURIComponent(watchUrl)}&trackId=${canonical.id || ''}&title=${encodeURIComponent(rawTitle)}&artist=${encodeURIComponent(rawArtist)}`;
            const log = `[AudioResolver] EXACT ID matched from catalog: ${directVideoId} for "${rawTitle}" by "${rawArtist}"`;
            console.log(log);
            // Persist if canonical track has a DB id
            if (canonical.id && !canonical.id.startsWith('yt-') && !canonical.id.startsWith('itunes-') && !canonical.id.startsWith('sp-')) {
                prisma_1.prisma.track.update({
                    where: { id: canonical.id },
                    data: {
                        youtubeId: directVideoId,
                        audioResolutionScore: 100,
                    }
                }).catch(() => { });
            }
            return {
                videoId: directVideoId,
                watchUrl,
                streamUrl,
                score: 100,
                verified: true,
                source: 'exact_catalog_id',
                decisionLog: log
            };
        }
        // 2. No direct ID: Fetch Candidates prioritizing Official Audio & Lyric Videos
        const candidates = await this.fetchCandidates(rawTitle, rawArtist, canonical.language, canonical.album);
        if (!candidates || candidates.length === 0) {
            const log = `[AudioResolver] Zero audio candidates retrieved for "${rawTitle}" by "${rawArtist}"`;
            console.warn(log);
            return {
                videoId: null,
                watchUrl: null,
                streamUrl: null,
                score: 0,
                verified: false,
                source: 'unverified_fallback',
                decisionLog: log
            };
        }
        // 3. Score Each Candidate
        const targetCleanTitle = cleanTitle(rawTitle);
        const targetCleanArtist = cleanArtist(rawArtist);
        const { movieOrContext } = extractPureSongTitle(rawTitle);
        const targetCleanMovie = movieOrContext ? cleanTitle(movieOrContext) : (canonical.album ? cleanTitle(canonical.album) : '');
        // Identify allowed terms in original title (e.g. if the original song IS a remix or reprise)
        const allowedRejectTerms = HARD_REJECT_TERMS.filter(term => rawTitle.toLowerCase().includes(term));
        const scored = [];
        const otherVersions = [];
        for (const cand of candidates) {
            let score = 0;
            const reasons = [];
            const candTitleLower = (cand.title || '').toLowerCase();
            const candCleanTitle = cleanTitle(cand.title || '');
            const uploaderLower = (cand.uploader || cand.channel || '').toLowerCase();
            const descLower = (cand.description || '').toLowerCase();
            // Check hard rejects
            let isHardRejected = false;
            let rejectedTerm = '';
            for (const term of HARD_REJECT_TERMS) {
                if (!allowedRejectTerms.includes(term) && (candTitleLower.includes(term) || uploaderLower.includes(term))) {
                    isHardRejected = true;
                    rejectedTerm = term;
                    break;
                }
            }
            if (isHardRejected) {
                reasons.push(`Hard reject: contains "${rejectedTerm}"`);
                otherVersions.push({
                    id: cand.id,
                    title: cand.title,
                    uploader: cand.uploader || cand.channel,
                    versionType: rejectedTerm
                });
                scored.push({
                    candidate: cand,
                    score: -999,
                    reasons,
                    isHardRejected: true,
                    versionType: rejectedTerm
                });
                continue;
            }
            // STRICT RULE 0: Reject AI-Generated Tracks
            const isAiCandidate = (candTitleLower.includes('ai cover') ||
                candTitleLower.includes('ai version') ||
                candTitleLower.includes('ai generated') ||
                candTitleLower.includes('suno') ||
                candTitleLower.includes('udio') ||
                candTitleLower.includes('voicify') ||
                candTitleLower.includes('rvc') ||
                uploaderLower.includes('suno') ||
                uploaderLower.includes('udio') ||
                uploaderLower.includes('ai cover') ||
                descLower.includes('suno.com') ||
                descLower.includes('udio.com') ||
                descLower.includes('generated with ai'));
            if (isAiCandidate) {
                reasons.push('Hard reject: AI-generated music strictly blocked by Zenify policy');
                otherVersions.push({
                    id: cand.id,
                    title: cand.title,
                    uploader: cand.uploader || cand.channel,
                    versionType: 'ai_generated'
                });
                scored.push({
                    candidate: cand,
                    score: -999,
                    reasons,
                    isHardRejected: true,
                    versionType: 'ai_generated'
                });
                continue;
            }
            // STRICT RULE 0.5: Incomplete Snippet / Teaser Detection (<= 65s for full-length songs)
            const isCandidateSnippet = (cand.duration && cand.duration > 0 && cand.duration <= 65);
            const isExpectedFullTrack = (!canonicalDur || canonicalDur >= 95);
            const isExplicitThemeOrIntro = targetCleanTitle.includes('theme') || targetCleanTitle.includes('intro') || targetCleanTitle.includes('teaser') || targetCleanTitle.includes('promo');
            if (isCandidateSnippet && isExpectedFullTrack && !isExplicitThemeOrIntro) {
                reasons.push(`Hard reject: Incomplete audio snippet/preview (${cand.duration}s <= 65s)`);
                otherVersions.push({
                    id: cand.id,
                    title: cand.title,
                    uploader: cand.uploader || cand.channel,
                    versionType: 'incomplete_snippet'
                });
                scored.push({
                    candidate: cand,
                    score: -999,
                    reasons,
                    isHardRejected: true,
                    versionType: 'incomplete_snippet'
                });
                continue;
            }
            // STRICT RULE 1: Never fetch cinematic video songs (contain movie dialogues, sound effects, intros)
            const isLyricKeyword = candTitleLower.includes('lyric') || candTitleLower.includes('lyrics') || candTitleLower.includes('lyrical');
            const isAudioKeyword = candTitleLower.includes('audio') || candTitleLower.includes('official audio') || uploaderLower.includes('- topic') || uploaderLower.endsWith('topic');
            const isCinematicVideoSong = (candTitleLower.includes('video song') ||
                candTitleLower.includes('music video') ||
                candTitleLower.includes('full video') ||
                candTitleLower.includes('official video') ||
                candTitleLower.includes('movie scene') ||
                candTitleLower.includes('climax scene') ||
                candTitleLower.includes('visualizer')) && !isAudioKeyword && !isLyricKeyword;
            if (isCinematicVideoSong) {
                reasons.push('Hard reject: Cinematic video song strictly excluded');
                otherVersions.push({
                    id: cand.id,
                    title: cand.title,
                    uploader: cand.uploader || cand.channel,
                    versionType: 'music_video'
                });
                scored.push({
                    candidate: cand,
                    score: -999,
                    reasons,
                    isHardRejected: true,
                    versionType: 'music_video'
                });
                continue;
            }
            // STRICT RULE 2: Exact Language Match (Reject candidates in another language)
            if (canonical.language) {
                const reqLang = canonical.language.toLowerCase().trim();
                const candCombined = `${candTitleLower} ${uploaderLower} ${descLower}`;
                const knownLanguages = ['tamil', 'telugu', 'hindi', 'malayalam', 'kannada', 'punjabi', 'bengali', 'marathi', 'gujarati', 'english', 'spanish', 'korean'];
                // Check if candidate title explicitly declares another conflicting language (e.g. "[Telugu]", "(Telugu)", "- Telugu", "Telugu Song", "Telugu Lyric")
                const titleConflicting = knownLanguages.filter(l => {
                    if (l === reqLang)
                        return false;
                    const langPat = new RegExp(`([\\[\\(\\-\\–\\|]\\s*${l}\\s*[\\]\\)\\-\\–\\|]|\\b${l}\\s*(version|audio|song|track|lyric|video)?\\b)`, 'i');
                    return langPat.test(candTitleLower);
                });
                if (titleConflicting.length > 0) {
                    const conf = titleConflicting.join(', ');
                    reasons.push(`Hard reject: Candidate title explicitly declares conflicting language (${conf}, requested ${reqLang})`);
                    otherVersions.push({
                        id: cand.id,
                        title: cand.title,
                        uploader: cand.uploader || cand.channel,
                        versionType: `lang_${conf}`
                    });
                    scored.push({
                        candidate: cand,
                        score: -999,
                        reasons,
                        isHardRejected: true,
                        versionType: `lang_${conf}`
                    });
                    continue;
                }
                // Secondary metadata check
                const conflictingLangs = knownLanguages.filter(l => l !== reqLang && candCombined.includes(l));
                if (conflictingLangs.length > 0 && !candTitleLower.includes(reqLang) && !candCombined.includes(reqLang)) {
                    const conf = conflictingLangs.join(', ');
                    reasons.push(`Hard reject: Language mismatch in metadata (contains ${conf}, requested ${reqLang})`);
                    otherVersions.push({
                        id: cand.id,
                        title: cand.title,
                        uploader: cand.uploader || cand.channel,
                        versionType: `lang_${conf}`
                    });
                    scored.push({
                        candidate: cand,
                        score: -999,
                        reasons,
                        isHardRejected: true,
                        versionType: `lang_${conf}`
                    });
                    continue;
                }
                if (candTitleLower.includes(reqLang)) {
                    score += 45;
                    reasons.push(`+45 Confirmed requested language in candidate title: ${reqLang}`);
                }
                else if (candCombined.includes(reqLang)) {
                    score += 20;
                    reasons.push(`+20 Confirmed requested language in metadata: ${reqLang}`);
                }
            }
            // STRICT RULE 2.5: Sequel & Part Number Strict Verification (Prevents Jailer 1 vs Jailer 2 confusion)
            const extractSequelTag = (str) => {
                if (!str)
                    return null;
                const s = str.toLowerCase();
                const match = s.match(/\b(part|pt|chapter|vol|volume)\s*([0-9]+|[ivx]+)\b/i) ||
                    s.match(/\b([2-9])\.0\b/) ||
                    s.match(/\b([2-9])\b/) ||
                    s.match(/\b(ii|iii|iv|v)\b/i);
                if (match) {
                    let val = match[2] || match[1];
                    if (val === 'ii')
                        return '2';
                    if (val === 'iii')
                        return '3';
                    if (val === 'iv')
                        return '4';
                    if (val === 'v')
                        return '5';
                    return val.toLowerCase();
                }
                return null;
            };
            const targetFullContext = `${rawTitle} ${canonical.album || ''} ${targetCleanMovie || ''}`;
            const candFullContext = `${cand.title || ''} ${cand.description || ''}`;
            const targetSequel = extractSequelTag(targetFullContext);
            const candSequel = extractSequelTag(candFullContext);
            if (targetSequel && targetSequel !== '1') {
                if (!candSequel || candSequel !== targetSequel) {
                    reasons.push(`Hard reject: Sequel mismatch (requested Part/Sequel ${targetSequel}, candidate has ${candSequel || 'none/Part 1'})`);
                    otherVersions.push({
                        id: cand.id,
                        title: cand.title,
                        uploader: cand.uploader || cand.channel,
                        versionType: `sequel_mismatch_${candSequel || 'original'}`
                    });
                    scored.push({
                        candidate: cand,
                        score: -999,
                        reasons,
                        isHardRejected: true,
                        versionType: `sequel_mismatch_${candSequel || 'original'}`
                    });
                    continue;
                }
                else {
                    score += 40;
                    reasons.push(`+40 Confirmed exact sequel/part match: ${targetSequel}`);
                }
            }
            else {
                // Target is original/Part 1: Strictly reject candidates from sequels (e.g. Jailer 2, Part 2)
                if (candSequel && candSequel !== '1') {
                    reasons.push(`Hard reject: Target is original/Part 1, but candidate is from Sequel/Part ${candSequel}`);
                    otherVersions.push({
                        id: cand.id,
                        title: cand.title,
                        uploader: cand.uploader || cand.channel,
                        versionType: `sequel_leak_${candSequel}`
                    });
                    scored.push({
                        candidate: cand,
                        score: -999,
                        reasons,
                        isHardRejected: true,
                        versionType: `sequel_leak_${candSequel}`
                    });
                    continue;
                }
            }
            // STRICT RULE 3: Duration Validation (Reject drift >12s caused by dialogue/intros/outros)
            if (canonicalDur && cand.duration && cand.duration > 0) {
                const diff = Math.abs(cand.duration - canonicalDur);
                const diffPct = (diff / canonicalDur) * 100;
                if (diff > 12 && diffPct > 6) {
                    reasons.push(`Hard reject: Duration mismatch of ${diff}s (>12s drift)`);
                    otherVersions.push({
                        id: cand.id,
                        title: cand.title,
                        uploader: cand.uploader || cand.channel,
                        versionType: 'duration_mismatch'
                    });
                    scored.push({
                        candidate: cand,
                        score: -999,
                        reasons,
                        isHardRejected: true,
                        versionType: 'duration_mismatch'
                    });
                    continue;
                }
                if (diff <= 3 || diffPct <= 3) {
                    score += 30;
                    reasons.push(`+30 Duration within ±3s/3% (diff ${diff}s)`);
                }
                else if (diff <= 7 || diffPct <= 6) {
                    score += 18;
                    reasons.push(`+18 Duration within ±7s (diff ${diff}s)`);
                }
                else {
                    score += 5;
                    reasons.push(`+5 Duration within ±12s (diff ${diff}s)`);
                }
            }
            // 4. Normalized Title Match (with transliteration vowel tolerance e.g. aa vs a)
            const simplifyVowels = (s) => s.replace(/aa+/g, 'a').replace(/ee+/g, 'e').replace(/ii+/g, 'i').replace(/oo+/g, 'o').replace(/uu+/g, 'u').replace(/(.)\1+/g, '$1');
            const candSimple = simplifyVowels(candCleanTitle);
            const targetSimple = simplifyVowels(targetCleanTitle);
            if (candCleanTitle === targetCleanTitle || candSimple === targetSimple) {
                score += 45;
                reasons.push('+45 Exact title match');
            }
            else if (candCleanTitle.startsWith(targetCleanTitle) || candSimple.startsWith(targetSimple) || targetCleanCleanContains(candCleanTitle, targetCleanTitle) || targetCleanCleanContains(candSimple, targetSimple)) {
                score += 30;
                reasons.push('+30 Substring title match');
            }
            else {
                const titleWords = targetSimple.split(' ').filter(w => w.length > 2);
                const matchCount = titleWords.filter(w => candSimple.includes(w)).length;
                if (titleWords.length > 0 && matchCount / titleWords.length >= 0.7) {
                    score += 20;
                    reasons.push(`+20 Fuzzy title match (${matchCount}/${titleWords.length} words)`);
                }
                else {
                    score -= 30;
                    reasons.push('-30 Weak title match');
                }
            }
            // Movie / Context Bonus
            if (targetCleanMovie && targetCleanMovie.length > 2 && (candCleanTitle.includes(targetCleanMovie) || candTitleLower.includes(targetCleanMovie))) {
                score += 20;
                reasons.push(`+20 Movie/context match: ${targetCleanMovie}`);
            }
            // 5. Strict Priority & Artist Matching
            const isTopicChannel = uploaderLower.includes('- topic') || uploaderLower.endsWith('topic');
            const cleanUploaderNoTopic = uploaderLower.replace(/- topic|topic/g, '').trim();
            const isTargetTopicChannel = isTopicChannel && (uploaderLower.includes(targetCleanArtist) ||
                targetCleanArtist.includes(cleanUploaderNoTopic));
            // If topic channel is for a completely different artist, hard reject immediately
            if (isTopicChannel && !isTargetTopicChannel && targetCleanArtist.length > 2) {
                reasons.push(`Hard reject: Topic channel for conflicting artist "${uploaderLower}"`);
                otherVersions.push({
                    id: cand.id,
                    title: cand.title,
                    uploader: cand.uploader || cand.channel,
                    versionType: 'wrong_artist_topic'
                });
                scored.push({
                    candidate: cand,
                    score: -999,
                    reasons,
                    isHardRejected: true,
                    versionType: 'wrong_artist_topic'
                });
                continue;
            }
            const verifiedRecordLabels = [
                'vevo', 't-series', 'sony music', 'zee music', 'think music', 'aditya music',
                'sun tv', 'sun pictures', 'saregama', 'tips', 'speed audio', 'divo',
                'orchard', 'trendmusic', 'anand audio', 'lahari', 'warner music',
                'universal music', 'def jam', 'interscope', 'columbia', 'atlantic records',
                'republic records', 'rca records', 'epic records', 'capitol records',
                'yrf', 'yash raj films', 'eros now', 'geetha arts', 'lyca productions'
            ];
            const isVerifiedLabel = verifiedRecordLabels.some(label => uploaderLower.includes(label));
            const isDirectArtistChannel = targetCleanArtist.length > 2 && (uploaderLower.includes(targetCleanArtist) ||
                targetCleanArtist.includes(cleanUploaderNoTopic.replace(/vevo|official/g, '').trim()));
            const isOfficialArtist = isDirectArtistChannel || isVerifiedLabel;
            const candContainsArtist = targetCleanArtist.length > 2 && (candTitleLower.includes(targetCleanArtist) ||
                targetCleanArtist.split(' ').filter(w => w.length > 2).some(w => candTitleLower.includes(w) || uploaderLower.includes(w)));
            const isOfficialAudioRelease = isTargetTopicChannel ||
                (isOfficialArtist && (candTitleLower.includes('official audio') || candTitleLower.includes('audio'))) ||
                descLower.includes('provided to youtube by') ||
                (isOfficialArtist && descLower.includes('released on'));
            const isOfficialLyricVideo = candTitleLower.includes('lyric video') ||
                candTitleLower.includes('lyrics video') ||
                candTitleLower.includes('official lyrics') ||
                candTitleLower.includes('lyrical video') ||
                candTitleLower.includes('lyrical') ||
                candTitleLower.includes('lyric') ||
                candTitleLower.includes('lyrics');
            const isOfficialTrack = isOfficialArtist && (candTitleLower.includes('song') ||
                candTitleLower.includes('track') ||
                candTitleLower.includes('video song') ||
                candTitleLower.includes('music video') ||
                candCleanTitle === targetCleanTitle ||
                candCleanTitle.startsWith(targetCleanTitle) ||
                targetCleanCleanContains(candCleanTitle, targetCleanTitle));
            if (isOfficialAudioRelease) {
                score += 60;
                reasons.push('+60 Priority 1: Official Audio release / Topic Channel');
            }
            else if (isOfficialLyricVideo) {
                score += 45;
                reasons.push('+45 Priority 2: Official Lyric Video');
            }
            else if (isOfficialTrack) {
                score += 35;
                reasons.push('+35 Priority 3: Official Label / Artist Song Release');
            }
            else if (isOfficialArtist) {
                score += 20;
                reasons.push('+20 Official Artist / Label Channel');
            }
            else if (candContainsArtist) {
                score += 15;
                reasons.push('+15 Mentions artist in title');
            }
            else if (targetCleanArtist.length > 2) {
                reasons.push(`Hard reject: Artist mismatch (candidate does not match requested artist "${targetCleanArtist}")`);
                otherVersions.push({
                    id: cand.id,
                    title: cand.title,
                    uploader: cand.uploader || cand.channel,
                    versionType: 'artist_mismatch'
                });
                scored.push({
                    candidate: cand,
                    score: -999,
                    reasons,
                    isHardRejected: true,
                    versionType: 'artist_mismatch'
                });
                continue;
            }
            else {
                score -= 150;
                reasons.push('-150 Channel and title do not match artist or verified label');
            }
            scored.push({
                candidate: cand,
                score,
                reasons,
                isHardRejected: false,
                versionType: isOfficialAudioRelease ? 'official_audio' : (isOfficialLyricVideo ? 'lyric_video' : (isOfficialTrack ? 'official_track' : 'other'))
            });
        }
        // Sort descending by score
        scored.sort((a, b) => b.score - a.score);
        const validCandidates = scored.filter(s => !s.isHardRejected && s.score > 0);
        const best = validCandidates.length > 0 ? validCandidates[0] : null;
        const SCORE_THRESHOLD = 50;
        let decisionLog = `[AudioResolver] Query: "${rawTitle}" - "${rawArtist}" (${canonical.language || 'unspecified lang'})\n`;
        scored.slice(0, 5).forEach((s, idx) => {
            decisionLog += `  #${idx + 1} [Score: ${s.score}] "${s.candidate.title}" (${s.candidate.id}) - ${s.candidate.uploader || 'Unknown uploader'} [${s.versionType}] | Reasons: ${s.reasons.join(', ')}\n`;
        });
        console.log(decisionLog);
        // Accept candidates meeting the threshold that are verified clean official audio, lyric video, or official track release
        if (best && best.score >= SCORE_THRESHOLD && !best.isHardRejected &&
            (best.versionType === 'official_audio' || best.versionType === 'lyric_video' || best.versionType === 'official_track')) {
            const bestVideoId = best.candidate.id;
            const watchUrl = `https://www.youtube.com/watch?v=${bestVideoId}`;
            const streamUrl = `/api/utils/stream-youtube?url=${encodeURIComponent(watchUrl)}&trackId=${canonical.id || ''}&title=${encodeURIComponent(rawTitle)}&artist=${encodeURIComponent(rawArtist)}`;
            // Persist chosen videoId, score, and other versions to database
            if (canonical.id && !canonical.id.startsWith('yt-') && !canonical.id.startsWith('itunes-') && !canonical.id.startsWith('sp-')) {
                prisma_1.prisma.track.update({
                    where: { id: canonical.id },
                    data: {
                        youtubeId: bestVideoId,
                        audioResolutionScore: best.score,
                        otherVersions: otherVersions.slice(0, 5)
                    }
                }).catch(() => { });
            }
            return {
                videoId: bestVideoId,
                watchUrl,
                streamUrl,
                score: best.score,
                verified: true,
                source: 'candidate_matched',
                otherVersions: otherVersions.slice(0, 5),
                decisionLog
            };
        }
        // Candidate failed verified official source threshold: strictly return null to prevent title collision audio hijacking
        const unverifiedLog = `[AudioResolver] UNVERIFIED: No verified clean official audio or official lyric video meeting threshold ${SCORE_THRESHOLD} (Best score ${best?.score || 0}) for "${rawTitle}" by "${rawArtist}". Rejecting unverified audio to prevent wrong song playback.`;
        console.warn(unverifiedLog);
        return {
            videoId: null,
            watchUrl: null,
            streamUrl: null,
            score: best?.score || 0,
            verified: false,
            source: 'unverified_fallback',
            otherVersions: otherVersions.slice(0, 5),
            decisionLog: `${decisionLog}\n${unverifiedLog}`
        };
    }
    /**
     * Fetch Candidates using parallel scrapers/APIs prioritizing Official Audio and Lyric releases
     */
    static async fetchCandidates(title, artist, language, album) {
        const primaryArtist = cleanArtist(artist);
        const langTag = language && language.trim().length > 1 ? `${language.trim()} ` : '';
        const candidateMap = new Map();
        const cleanT = cleanTitle(title);
        const { movieOrContext } = extractPureSongTitle(title);
        const contextAlbum = movieOrContext || album || '';
        const movieTag = contextAlbum ? `${cleanTitle(contextAlbum)} ` : '';
        const queries = [
            `${primaryArtist} ${cleanT} ${movieTag}${langTag}official audio`.trim(),
            `${primaryArtist} ${cleanT} ${movieTag}${langTag}song`.trim(),
            `${primaryArtist} ${title} ${langTag}official audio`.trim(),
            `${primaryArtist} ${cleanT} ${movieTag}${langTag}official lyric video`.trim(),
            `${primaryArtist} ${cleanT} ${langTag}- topic`.trim(),
            `${primaryArtist} ${cleanT} ${langTag}audio`.trim()
        ];
        // Priority 1: RapidAPI YouTube Music / play-dl
        try {
            const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('./external-metadata.service.js')));
            const rapidResults = await ExternalMetadataService.searchYoutubeRapidAPI(queries[0]).catch(() => []);
            if (rapidResults && rapidResults.length > 0) {
                for (const r of rapidResults) {
                    if (r.id && !candidateMap.has(r.id)) {
                        candidateMap.set(r.id, {
                            id: r.id,
                            title: r.title,
                            uploader: r.uploader || r.channel,
                            duration: r.duration
                        });
                    }
                }
            }
        }
        catch { }
        // Priority 2: yt-dlp flat-playlist candidates using clean direct query
        // Priority 2: yt-dlp flat-playlist candidates using clean direct query prioritizing official releases
        if (candidateMap.size < 8) {
            try {
                const directSearchQuery = `${primaryArtist} ${cleanT} ${movieTag}${langTag}official audio`.trim();
                const { stdout } = await (0, external_metadata_service_js_1.runYtDlp)([
                    '--socket-timeout', '12',
                    '--no-check-certificates',
                    '--dump-json',
                    '--flat-playlist',
                    '--no-warnings',
                    `ytsearch10:${directSearchQuery}`
                ]);
                const lines = stdout.trim().split('\n').filter(l => l.trim());
                for (const line of lines) {
                    try {
                        const parsed = JSON.parse(line);
                        if (parsed.id && !candidateMap.has(parsed.id)) {
                            candidateMap.set(parsed.id, {
                                id: parsed.id,
                                title: parsed.title,
                                uploader: parsed.uploader || parsed.channel,
                                duration: parsed.duration,
                                description: parsed.description
                            });
                        }
                    }
                    catch { }
                }
            }
            catch (ytErr) {
                console.warn(`[AudioResolver] yt-dlp candidate search: ${ytErr.message?.slice(0, 80)}`);
            }
        }
        // Priority 2.5: If still low candidates, try title + artist query without extra tags
        if (candidateMap.size < 4) {
            try {
                const broadSearchQuery = `${primaryArtist} ${cleanT} ${movieTag}${langTag}`.trim();
                const { stdout } = await (0, external_metadata_service_js_1.runYtDlp)([
                    '--socket-timeout', '12',
                    '--no-check-certificates',
                    '--dump-json',
                    '--flat-playlist',
                    '--no-warnings',
                    `ytsearch8:${broadSearchQuery}`
                ]);
                const lines = stdout.trim().split('\n').filter(l => l.trim());
                for (const line of lines) {
                    try {
                        const parsed = JSON.parse(line);
                        if (parsed.id && !candidateMap.has(parsed.id)) {
                            candidateMap.set(parsed.id, {
                                id: parsed.id,
                                title: parsed.title,
                                uploader: parsed.uploader || parsed.channel,
                                duration: parsed.duration,
                                description: parsed.description
                            });
                        }
                    }
                    catch { }
                }
            }
            catch { }
        }
        // Priority 3: Fallback scrapers with clean song query
        if (candidateMap.size < 5) {
            try {
                const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('./external-metadata.service.js')));
                const fallbackResults = await ExternalMetadataService.searchYoutubeDirect(`${primaryArtist} ${cleanT} ${movieTag}${langTag}official audio`.trim()).catch(() => []);
                for (const fb of fallbackResults) {
                    if (fb.id && !candidateMap.has(fb.id)) {
                        candidateMap.set(fb.id, {
                            id: fb.id,
                            title: fb.title,
                            uploader: fb.uploader || fb.channel,
                            duration: fb.duration
                        });
                    }
                }
            }
            catch { }
        }
        return Array.from(candidateMap.values()).slice(0, 10);
    }
}
exports.AudioResolverService = AudioResolverService;
function targetCleanCleanContains(haystack, needle) {
    if (!haystack || !needle)
        return false;
    return haystack.includes(needle);
}
