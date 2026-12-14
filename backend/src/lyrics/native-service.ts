import { best, compatible, languageHint, nativeSource, tokens, validSource, videoIdFor, type NativeQuery, type Source } from './native-resolution';
import { providers } from './native-providers';
import type { LyricsDoc } from './types';
const MEM = 30 * 60000, DISK = 24 * 60 * 60000;
const memory = new Map<string, {
    doc: LyricsDoc | null;
    until: number;
}>();
const active = new Map<string, {
    latest: LyricsDoc | null;
    promise: Promise<LyricsDoc | null>;
    version: number;
}>();
const cacheKey = (q: NativeQuery) => JSON.stringify([q.trackId || '', q.title.trim().toLowerCase(), q.artist.trim().toLowerCase(), q.album || '', q.duration || 0, q.language || '', q.videoId || '', q.preferredProvider || 'auto']);
function remember(key: string, doc: LyricsDoc | null) { memory.delete(key); memory.set(key, { doc, until: Date.now() + (doc ? MEM : 30000) }); while (memory.size > 32)
    memory.delete(memory.keys().next().value!); }
export async function resolveNative(q: NativeQuery, opts: {
    force?: boolean;
    progress?: boolean;
    onCandidate?: (d: LyricsDoc) => void;
} = {}): Promise<{
    doc: LyricsDoc | null;
    pending: boolean;
}> {
    const key = cacheKey(q);
    let state = active.get(key);
    if (opts.force && !state)
        memory.delete(key);
    const cached = memory.get(key);
    if (!state && !opts.force && cached && cached.until > Date.now())
        return { doc: cached.doc, pending: false };
    if (!state) {
        if (active.size >= 32)
            throw new Error('Lyrics resolver busy');
        const controller = new AbortController();
        const results: LyricsDoc[] = [];
        const chosen = q.preferredProvider || 'auto';
        const jobs = Object.entries(providers).filter(([id]) => chosen === 'auto' || id === chosen);
        const current = { latest: null as LyricsDoc | null, promise: Promise.resolve(null as LyricsDoc | null), version: 0 };
        state = current;
        active.set(key, current);
        current.promise = (async () => { const timer = setTimeout(() => controller.abort(), 7000); try {
            await Promise.race([Promise.allSettled(jobs.map(async ([, provider]) => { const d = await provider(q, controller.signal); if (controller.signal.aborted || !d || !compatible(d, q))
                    return; results.push(d); current.latest = best(results, q.language, chosen); current.version++; if (current.latest && current.latest.syncLevel !== 'plain')
                    opts.onCandidate?.(current.latest); })), new Promise<void>(resolve => controller.signal.addEventListener('abort', () => resolve(), { once: true }))]);
            const final = best(results, q.language, chosen);
            remember(key, final);
            return final;
        }
        finally {
            clearTimeout(timer);
            controller.abort();
            active.delete(key);
        } })();
    }
    if (!opts.progress)
        return { doc: await state.promise, pending: false };
    const done = await Promise.race([state.promise.then(doc => ({ doc, pending: false })), new Promise<{
            doc: LyricsDoc | null;
            pending: boolean;
        }>(r => setTimeout(() => r({ doc: state!.latest?.syncLevel !== 'plain' ? state!.latest : null, pending: true }), 550))]);
    return done;
}
// Database cache only contains records written by this resolver. Old AI and ambiguous sources are ignored.
export async function resolveTrackLyrics(input: any, opts: {
    force?: boolean;
    progress?: boolean;
} = {}) {
    const { prisma } = await import('../utils/prisma');
    const id = String(input.trackId || '').slice(0, 200);
    let track: any = null;
    if (id)
        track = await prisma.track.findFirst({ where: { OR: [{ id }, { youtubeId: id.replace(/^yt[:-]/, '') }] }, include: { artist: true, album: true } }).catch(() => null);
    const cleanArtist = (v: unknown) => {
        const s = String(v || '').trim();
        return /^(unknown(\s+artist)?|various(\s+artists)?|zenify(\s+music)?|n\/a|none)$/i.test(s) ? '' : s;
    };
    const title = String(input.title || track?.title || '').trim().slice(0, 300), artist = (cleanArtist(input.artist) || cleanArtist(track?.artist?.name) || cleanArtist(track?.primaryArtists) || '').slice(0, 300), album = String(input.album || track?.album?.title || '').slice(0, 300);
    if (!title)
        return { doc: null, pending: false, track };
    const provider = validSource(input.provider) ? input.provider : 'auto';
    const duration = Number(input.duration || track?.duration);
    const q: NativeQuery = { trackId: track?.id || id, title, artist, album, duration: Number.isFinite(duration) && duration > 0 ? duration : undefined, language: languageHint(title, album, String(input.language || track?.language || '')), videoId: videoIdFor(track?.youtubeId, input.videoId, id, track?.audioUrl), preferredProvider: provider };
    const fingerprint = cacheKey(q);
    if (track && provider === 'auto' && !opts.force) {
        const c = await prisma.lyrics.findUnique({ where: { trackId: track.id } }).catch(() => null);
        const body = c?.contentJson as any;
        if (c && !c.aiGenerated && !c.aiSynced && nativeSource(c.provider) && c.expiresAt && c.expiresAt.getTime() > Date.now() && body?.nativeVersion === 1 && body?.key === fingerprint && Array.isArray(body.lines)) {
            const d: LyricsDoc = { syncLevel: c.syncLevel as any, providerId: c.provider, providerRef: c.providerRef || undefined, language: c.language || undefined, instrumental: c.instrumental, aiGenerated: false, aiSynced: false, lines: body.lines, credits: body.credits };
            if (compatible(d, q))
                return { doc: d, pending: false, track };
        }
    }
    const result = await resolveNative(q, opts);
    if (track && provider === 'auto' && !result.pending && result.doc && result.doc.syncLevel !== 'plain') {
        const d = result.doc;
        const data = { syncLevel: d.syncLevel, provider: d.providerId, providerRef: d.providerRef, language: q.language || null, instrumental: d.instrumental, aiGenerated: false, aiSynced: false, contentJson: JSON.parse(JSON.stringify({ nativeVersion: 1, key: fingerprint, lines: d.lines, credits: d.credits || [] })), fetchedAt: new Date(), expiresAt: new Date(Date.now() + DISK) };
        await prisma.lyrics.upsert({ where: { trackId: track.id }, create: { trackId: track.id, ...data }, update: data }).catch(() => { });
    }
    return { ...result, track };
}
export function legacyResponse(doc: LyricsDoc | null, pending = false) { return { success: !!doc, status: pending ? 'processing' : doc ? 'available' : 'not_found', source: doc?.instrumental ? 'INSTRUMENTAL' : doc?.providerId, provider: doc?.providerId, syncedTokens: tokens(doc), plainLyrics: doc?.instrumental ? 'instrumental' : doc?.lines.map(l => l.text).join('\n') || '', hasSynced: !!doc && doc.syncLevel !== 'plain', autoGenerated: false, doc }; }
