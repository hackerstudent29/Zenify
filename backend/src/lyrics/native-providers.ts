import type { LyricsDoc } from './types';
import { MatchingGuard as M } from './matching-guard';
import { languageCompatible } from './native-language';
import { best, compatible, durationOK, fromRaw, parseLyricsPlus, type NativeQuery, type Source } from './native-resolution';
const mirrors = ['https://lyricsplus.prjktla.my.id', 'https://lyricsplus.atomix.one', 'https://lyricsplus.binimum.org', 'https://lyricsplus.prjktla.workers.dev'];
const params = (v: Record<string, unknown>) => new URLSearchParams(Object.entries(v).filter(([, x]) => x !== undefined && x !== null && x !== '').map(([k, x]) => [k, String(x)]));
async function get(url: string, signal: AbortSignal, ms = 3500, body?: unknown, origin?: string) { try {
    const r = await fetch(url, { signal: AbortSignal.any([signal, AbortSignal.timeout(ms)]), headers: { 'User-Agent': 'Zenify/1.0', 'Accept': 'application/json, text/plain', ...(body ? { 'Content-Type': 'application/json', Origin: origin || 'https://music.youtube.com' } : {}) }, ...(body ? { method: 'POST', body: JSON.stringify(body) } : {}) });
    if (!r.ok)
        return null;
    const reader = r.body?.getReader();
    if (!reader)
        return null;
    const chunks: Uint8Array[] = [];
    let n = 0;
    for (;;) {
        const a = await reader.read();
        if (a.done)
            break;
        n += a.value.length;
        if (n > 2000000) {
            await reader.cancel();
            return null;
        }
        chunks.push(a.value);
    }
    const str = new TextDecoder().decode(Buffer.concat(chunks));
    try {
        return JSON.parse(str);
    }
    catch {
        return str;
    }
}
catch {
    return null;
} }
const title = (q: NativeQuery) => M.normalizeTitle(q.title) || q.title;
const artist = (q: NativeQuery) => {
    const raw = (M.normalizeArtist(q.artist) || q.artist || '').trim();
    return /^(unknown(\s+artist)?|various(\s+artists)?|zenify(\s+music)?|n\/a|none)$/i.test(raw) ? '' : raw;
};
function rank(q: NativeQuery, rows: any[]) { const a = artist(q); return rows.filter(x => x && typeof x === 'object' && x.byModel !== true && (!q.language || (!M.isLanguageConflicted(x.title || x.trackName || '', q.language) && !M.isLanguageConflicted(x.album || x.albumName || '', q.language) && languageCompatible(x.syncedLyrics || x.plainLyrics || '', q.language))) && durationOK(Number(x.duration ?? x.durationSeconds), q.duration)).map(x => { const ct = x.trackName || x.title || x.name || '', ca = x.artistName || x.artist || ''; const queryArtist = a || ca || 'artist'; const score = M.scoreCandidate({ ...q, artist: queryArtist, duration: undefined, language: undefined }, { title: ct, artist: ca || queryArtist, album: x.albumName || x.album, duration: x.duration ?? x.durationSeconds, isrc: x.isrc, raw: x }, Infinity); return { x, score }; }).filter(x => x.score >= 1000).sort((a, b) => b.score - a.score).map(x => x.x); }
async function youlyplus(q: NativeQuery, s: AbortSignal) { const docs = await Promise.all(mirrors.map(async (base) => { const p = await get(`${base}/v2/lyrics/get?${params({ title: title(q), artist: artist(q), duration: q.duration, album: q.album, id: q.videoId })}`, s); if (!p || typeof p !== 'object' || p.byModel === true || p.metadata?.byModel === true)
    return null; const m = p.metadata; if (m && (m.title || m.artist) && !rank(q, [{ title: m.title || q.title, artist: m.artist || q.artist, duration: m.duration }]).length)
    return null; const d = parseLyricsPlus(p) || fromRaw(p.syncedLyrics || p.plainLyrics, 'youlyplus'); return d && compatible(d, q) ? d : null; })); return best(docs.filter((x): x is LyricsDoc => !!x), q.language); }
async function lrclib(q: NativeQuery, s: AbortSignal) { const base = 'https://lrclib.net/api/'; const requests = [get(base + 'get?' + params({ track_name: title(q), artist_name: artist(q), album_name: q.album, duration: [210, 240].includes(q.duration || 0) ? undefined : q.duration }), s, 3800), get(base + 'search?' + params({ track_name: title(q), artist_name: artist(q) }), s, 4200), get(base + 'search?' + params({ q: `${title(q)} ${q.language || ''} ${artist(q)}` }), s, 4200)]; const results = await Promise.all(requests); const rows = rank(q, results.flatMap(x => Array.isArray(x) ? x : x ? [x] : [])); const docs: LyricsDoc[] = []; for (const x of rows.slice(0, 12)) {
    if (x.instrumental === true) {
        docs.push({ providerId: 'lrclib_instrumental', syncLevel: 'plain', lines: [], instrumental: true, aiGenerated: false, aiSynced: false });
        continue;
    }
    for (const [raw, id] of [[x.syncedLyrics, 'lrclib_synced'], [x.plainLyrics, 'lrclib_plain']]) {
        const d = fromRaw(raw, id);
        if (d && compatible(d, q))
            docs.push(d);
    }
} return best(docs, q.language); }
async function lrcRed(q: NativeQuery, s: AbortSignal) { const base = 'https://lrc.red'; const results = await Promise.all([`${title(q)} ${artist(q)}`, `${title(q)} ${q.language || ''} ${artist(q)}`.trim(), title(q)].map(x => get(`${base}/search.json?${params({ q: x })}`, s))); const ranked = rank(q, results.flatMap(x => Array.isArray(x) ? x : Array.isArray(x?.hits) ? x.hits : [])); const ids = [...new Set(ranked.map(x => x.isrc).filter(x => typeof x === 'string' && /^[a-z0-9-]{8,20}$/i.test(x)))].slice(0, 8); const docs = await Promise.all(ids.map(async (id) => { const raw = await get(`${base}/s/${encodeURIComponent(id)}.lrc`, s, 3000); const d = fromRaw(raw, 'lrc_red'); return d && d.syncLevel !== 'plain' && compatible(d, q) ? d : null; })); return best(docs.filter((x): x is LyricsDoc => !!x), q.language); }
async function simp(q: NativeQuery, s: AbortSignal) { if (!q.videoId)
    return null; for (const base of ['https://api-lyrics.simpmusic.org/v1/', 'https://vivi-yt-music-server.onrender.com/v1/']) {
    const p = await get(base + q.videoId, s, 3000);
    if (p?.type !== 'success' || !Array.isArray(p.data))
        continue;
    const a = p.data.filter((x: any) => x.byModel !== true && (!q.duration || !x.durationSeconds || Math.abs(x.durationSeconds - q.duration) <= 4)).sort((a: any, b: any) => Math.abs((a.durationSeconds || q.duration || 0) - (q.duration || 0)) - Math.abs((b.durationSeconds || q.duration || 0) - (q.duration || 0)));
    for (const x of a) {
        const d = fromRaw(x.richSyncLyrics || x.syncedLyrics || x.plainLyric, 'simpmusic');
        if (d && compatible(d, q))
            return d;
    }
} return null; }
const client = (web = false) => ({ clientName: web ? 'WEB' : 'WEB_REMIX', clientVersion: `${web ? '2' : '1'}.${new Date().toISOString().slice(0, 10).replace(/-/g, '')}.01.00`, hl: 'en', gl: 'IN' });
function yt(endpoint: string, body: object, s: AbortSignal, web = false) { const origin = web ? 'https://www.youtube.com' : 'https://music.youtube.com'; return get(`${origin}/youtubei/v1/${endpoint}`, s, 3500, { context: { client: client(web) }, ...body }, origin); }
function walk(x: any, field: string): any[] { if (!x || typeof x !== 'object')
    return []; const out = x[field] ? [x[field]] : []; for (const v of Object.values(x))
    if (v && typeof v === 'object')
        out.push(...walk(v, field)); return out; }
async function officialFor(id: string, s: AbortSignal) { const next = await yt('next', { videoId: id }, s); const tab = walk(next, 'tabRenderer').find(t => !t.unselectable && (/lyrics/i.test(t.tabIdentifier || '') || /lyric|பாடல்|வரிகள்|సాహిత్యం|गीत|गाने/i.test(t.title || '')) && t.endpoint?.browseEndpoint?.browseId); if (!tab)
    return null; const data = await yt('browse', { browseId: tab.endpoint.browseEndpoint.browseId }, s); const description = walk(data, 'musicDescriptionShelfRenderer')[0]?.description?.runs; if (Array.isArray(description))
    return fromRaw(description.map(r => r.text || '').join(''), 'innertube_official'); const rows = walk(data, 'timedLyricsModel')[0]?.lyricsData; if (!Array.isArray(rows))
    return null; const lrc = rows.map(r => stamp(Number(r.cueRange?.startTimeMilliseconds), r.lyricLine)).filter(Boolean).join('\n'); return fromRaw(lrc, 'innertube_official'); }
function stamp(ms: number, t: unknown) { return Number.isFinite(ms) && ms >= 0 && typeof t === 'string' && t.trim() ? `[${Math.floor(ms / 60000)}:${String(Math.floor(ms / 1000) % 60).padStart(2, '0')}.${String(Math.floor(ms % 1000)).padStart(3, '0')}]${t.trim()}` : ''; }
async function youtube(q: NativeQuery, s: AbortSignal) { if (q.videoId) {
    const d = await officialFor(q.videoId, s);
    if (d && compatible(d, q))
        return d;
} const results = await yt('search', { query: `${title(q)} ${artist(q)}`, params: 'EgWKAQIIAWoKEAMQBBAJEAoQBQ%3D%3D' }, s); const rows = walk(results, 'musicResponsiveListItemRenderer').map(r => ({ id: r.playlistItemData?.videoId || r.overlay?.musicItemThumbnailOverlayRenderer?.content?.musicPlayButtonRenderer?.playNavigationEndpoint?.watchEndpoint?.videoId, title: r.flexColumns?.[0]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs?.map((x: any) => x.text).join(''), artist: r.flexColumns?.[1]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs?.filter((x: any) => x.navigationEndpoint?.browseEndpoint).map((x: any) => x.text).join(', ') })); for (const r of rank(q, rows).slice(0, 3)) {
    if (!/^[\w-]{11}$/.test(r.id) || r.id === q.videoId)
        continue;
    const d = await officialFor(r.id, s);
    if (d && compatible(d, q))
        return d;
} return null; }
async function subtitles(q: NativeQuery, s: AbortSignal) { if (!q.videoId)
    return null; const data = await yt('get_transcript', { params: Buffer.from('\n\x0b' + q.videoId).toString('base64') }, s, true); const rows = walk(data, 'transcriptCueRenderer'); const raw = rows.map(r => stamp(Number(r.startOffsetMs), String(r.cue?.simpleText || '').replace(/^♪|♪$/g, '').trim())).filter(Boolean).join('\n'); const newer = walk(data, 'transcriptSegmentRenderer').map(r => stamp(Number(r.startMs), r.snippet?.runs?.map((x: any) => x.text).join(''))).filter(Boolean).join('\n'); return fromRaw(raw || newer, 'youtube_subtitle'); }
export const providers: Record<Exclude<Source, 'auto'>, (q: NativeQuery, s: AbortSignal) => Promise<LyricsDoc | null>> = { youlyplus, lrc_red: lrcRed, lrclib, simpmusic: simp, youtube, youtube_subtitle: subtitles };
