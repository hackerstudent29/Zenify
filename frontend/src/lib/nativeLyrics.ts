import api from '@/lib/api';
import { transliterateLineRuleBased } from '@/lib/indic-transliterator';
export const providerIds = ['auto', 'youlyplus', 'lrc_red', 'lrclib', 'simpmusic', 'youtube', 'youtube_subtitle'] as const;
export type LyricsProvider = typeof providerIds[number];
const preferences = new Map<string, LyricsProvider>();
export function getLyricsProvider(id: string): LyricsProvider { try {
    const v = localStorage.getItem('zenify:native-lyrics:provider:' + id);
    if (providerIds.includes(v as LyricsProvider))
        return v as LyricsProvider;
}
catch { } return preferences.get(id) || 'auto'; }
export function setLyricsProvider(id: string, p: LyricsProvider) { preferences.set(id, p); try {
    localStorage.setItem('zenify:native-lyrics:provider:' + id, p);
}
catch { } window.dispatchEvent(new CustomEvent('zenify:lyrics-provider', { detail: { id, provider: p } })); }
export const lyricsKey = (id: string, p: LyricsProvider) => ['lyrics', id, 'native-v1', p] as const;
export interface NativeLyricsData {
    status: 'processing' | 'available' | 'not_found';
    syncedTokens: any[];
    plainLyrics: string;
    source?: string;
    qualityBadge?: 'Word by word' | 'Synced' | 'Unsynced';
    romanizedSyncedLyrics?: any[];
    romanizedLyrics?: string;
    romanizedLang?: string;
    credits?: string[];
    message?: string;
    isAiGenerated: false;
}
const mem = new Map<string, {
    until: number;
    data: NativeLyricsData;
}>();
const key = (track: any, p: LyricsProvider) => JSON.stringify([track.id, track.title, typeof track.artist === 'string' ? track.artist : track.artist?.name || track.artistName || '', track.album?.title || track.album || '', track.language || '', track.duration || 0, track.youtubeId || '', p]);
let db: Promise<IDBDatabase | null> | undefined;
function disk() { if (!db)
    db = new Promise(resolve => { try {
        const req = indexedDB.open('zenify-native-lyrics-v1', 1);
        req.onupgradeneeded = () => req.result.createObjectStore('lyrics');
        req.onsuccess = () => resolve(req.result);
        req.onerror = () => resolve(null);
        req.onblocked = () => resolve(null);
    }
    catch {
        resolve(null);
    } }); return db; }
async function read(k: string): Promise<NativeLyricsData | undefined> { const m = mem.get(k); if (m && m.until > Date.now())
    return m.data; try {
    const d = await disk();
    if (!d)
        return;
    return await new Promise(resolve => { const r = d.transaction('lyrics', 'readonly').objectStore('lyrics').get(k); r.onsuccess = () => resolve(r.result?.until > Date.now() ? r.result.data : undefined); r.onerror = () => resolve(undefined); });
}
catch {
    return undefined;
} }
async function save(k: string, data: NativeLyricsData) { if (data.status !== 'available')
    return; mem.delete(k); mem.set(k, { until: Date.now() + 30 * 60000, data }); while (mem.size > 32)
    mem.delete(mem.keys().next().value!); try {
    const d = await disk();
    if (!d)
        return;
    const t = d.transaction('lyrics', 'readwrite');
    const store = t.objectStore('lyrics');
    if (data.syncedTokens.length)
        store.put({ until: Date.now() + 24 * 60 * 60000, data }, k);
    else
        store.delete(k);
    const r = store.openCursor();
    r.onsuccess = () => { const c = r.result; if (c) {
        if (c.value.until < Date.now())
            c.delete();
        c.continue();
    } };
}
catch { } }
export function convertNative(doc: any, pending = false): NativeLyricsData { const lines = Array.isArray(doc?.lines) ? doc.lines : []; const sync = doc && doc.syncLevel !== 'plain'; const usable = doc && !doc.aiGenerated && !doc.aiSynced && !String(doc.syncLevel).startsWith('ai-'); const syncedTokens = usable && sync ? lines.map((l: any) => ({ time: l.startMs / 1000, endTime: l.endMs / 1000, text: l.text, words: l.words?.map((w: any) => ({ word: w.text, accent: w.accent, newLine: w.newLine, time: w.startMs / 1000, endTime: w.endMs / 1000 })), isBackground: l.isBackground, alignment: l.alignment, agent: l.agent, groupId: l.groupId, translation: l.translation, romanization: l.romanization })) : []; const hasRom = usable && lines.some((l: any) => l.romanization); const romanizedSyncedLyrics = hasRom && sync ? syncedTokens.map((l: any) => ({ ...l, text: l.romanization || transliterateLineRuleBased(l.text), words: undefined })) : undefined; return { status: pending ? 'processing' : usable ? 'available' : 'not_found', syncedTokens, plainLyrics: usable ? (doc.instrumental ? 'instrumental' : lines.map((l: any) => l.text).join('\n')) : '', source: usable ? (doc.instrumental ? 'INSTRUMENTAL' : doc.providerId) : undefined, qualityBadge: usable ? (doc.syncLevel === 'word' ? 'Word by word' : sync ? 'Synced' : 'Unsynced') : undefined, romanizedSyncedLyrics, romanizedLyrics: hasRom ? lines.map((l: any) => l.romanization || transliterateLineRuleBased(l.text)).join('\n') : undefined, credits: usable ? doc.credits : undefined, isAiGenerated: false }; }
export async function fetchNativeLyrics(track: any, provider: LyricsProvider, options: {
    force?: boolean;
    signal?: AbortSignal;
    progress?: boolean;
} = {}): Promise<NativeLyricsData> { const k = key(track, provider); if (!options.force) {
    const cached = await read(k);
    if (cached)
        return cached;
} if (options.signal?.aborted)
    throw new DOMException('Aborted', 'AbortError'); const res = await api.get(`lyrics/${encodeURIComponent(track.id || 'local')}`, { params: { title: track.title, artist: typeof track.artist === 'string' ? track.artist : track.artist?.name || track.artistName || '', album: track.album?.title || (typeof track.album === 'string' ? track.album : ''), language: track.language, duration: track.duration, videoId: track.youtubeId, provider, force: options.force ? 'true' : undefined, progress: options.progress ? 'true' : undefined }, signal: options.signal, timeout: 12000 }); const data = convertNative(res.data?.doc, res.data?.status === 'pending'); if (!options.signal?.aborted)
    await save(k, data); return data; }
