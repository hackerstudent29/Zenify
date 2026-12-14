import type { LyricsDoc, LyricsLine, TrackMetadataQuery } from './types';
import { parseNativeLrc } from './native-lrc';
import { languageCompatible, languageAffinity } from './native-language';
export const sources = ['auto', 'youlyplus', 'lrc_red', 'lrclib', 'simpmusic', 'youtube', 'youtube_subtitle'] as const;
export type Source = typeof sources[number];
export type NativeQuery = TrackMetadataQuery & {
    videoId?: string;
    preferredProvider?: Source;
};
export const validSource = (s: unknown): s is Source => sources.includes(s as Source);
const key = (x: unknown) => String(x ?? '').toLowerCase().replace(/[^\p{L}\p{M}\p{N}]+/gu, ' ').trim();
const text = (x: any): string => typeof x === 'string' ? x.trim() : typeof x?.text === 'string' ? x.text.trim() : '';
const time = (x: any): number | undefined => typeof x === 'number' && Number.isFinite(x) && x >= 0 ? Math.trunc(x) : undefined;
const tr = (l?: LyricsLine) => key(l?.translation) === key(l?.text) ? '' : text(l?.translation);
const timed = (d: LyricsDoc) => d.syncLevel !== 'plain';
const words = (d: LyricsDoc) => d.lines.some(l => l.words?.some(w => text(w.text) && w.endMs > w.startMs));
const translated = (d: LyricsDoc) => d.lines.filter(l => !l.isBackground && tr(l)).length;
export function tier(d: LyricsDoc) { return !timed(d) ? 0 : (translated(d) ? 3 : 1) + (words(d) ? 1 : 0); }
export function matchesSource(id: string, source: Source) { return source === 'auto' || (source === 'youtube' ? id.startsWith('innertube') || (id.startsWith('youtube') && !id.startsWith('youtube_subtitle')) : id.startsWith(source)); }
export const nativeSource = (id: string) => sources.slice(1).some(s => matchesSource(id, s));
export function enrich(d: LyricsDoc, others: LyricsDoc[]): LyricsDoc {
    const lines = d.lines.map(l => ({ ...l }));
    for (const donor of others) {
        if (donor === d || donor.aiGenerated || donor.aiSynced || donor.syncLevel.startsWith("ai-"))
            continue;
        const same = donor.lines.length === lines.length && lines.every((l, i) => key(l.text) !== '' && key(l.text) === key(donor.lines[i].text));
        if (!timed(donor) && !same)
            continue;
        for (const [i, l] of lines.entries()) {
            if (l.isBackground || tr(l) || !key(l.text))
                continue;
            const match = !timed(donor) ? donor.lines[i] : donor.lines.filter(x => !x.isBackground && tr(x) && key(x.text) === key(l.text) && (same || key(l.text).length >= 8) && Math.abs(x.startMs - l.startMs) <= 900).sort((a, b) => Math.abs(a.startMs - l.startMs) - Math.abs(b.startMs - l.startMs))[0];
            if (tr(match))
                l.translation = tr(match);
        }
    }
    return { ...d, lines };
}
const scripts: Record<string, RegExp> = { korean: /\p{Script=Hangul}/u, japanese: /[\u3040-\u30ff]/u, tamil: /\p{Script=Tamil}/u, telugu: /\p{Script=Telugu}/u, hindi: /\p{Script=Devanagari}/u, malayalam: /\p{Script=Malayalam}/u, kannada: /\p{Script=Kannada}/u, punjabi: /\p{Script=Gurmukhi}/u, bengali: /\p{Script=Bengali}/u, arabic: /\p{Script=Arabic}/u };
export function languageHint(title: string, album = '', given = '') { const explicit = Object.keys(scripts).find(l => new RegExp(`\\b${l}\\b`, 'i').test(`${title} ${album}`)); return explicit || Object.keys(scripts).find(l => scripts[l].test(title)) || (!['', 'unknown', 'other', 'music', 'regional', 'global', 'universal'].includes(given.toLowerCase()) ? given.toLowerCase() : ''); }
export function affinity(d: LyricsDoc, language = '') { return Math.max(-60, Math.min(60, languageAffinity(d.lines.map(l => l.text).join('\n'), language))); }
export function best(docs: LyricsDoc[], language = '', preferred: Source = 'auto'): LyricsDoc | null {
    let winner: LyricsDoc | null = null, high = -Infinity;
    for (const raw of docs) {
        if (!raw.lines.length && !raw.instrumental || raw.aiGenerated || raw.aiSynced || raw.syncLevel.startsWith("ai-"))
            continue;
        const d = timed(raw) ? enrich(raw, docs) : raw;
        const id = d.providerId;
        const quality = id.startsWith('youlyplus') ? 5 : id.startsWith('lrc_red') ? 4 : id.startsWith('lrclib') ? 3 : id.startsWith('simpmusic') ? 2 : id.startsWith('youtube_subtitle') ? 0 : 1;
        const score = (preferred !== 'auto' && matchesSource(id, preferred) ? 50000 : 0) + tier(d) * 10000 + (affinity(d, language) + 60) * 50 + Math.min(translated(d), 100) * 10 + quality;
        if (score > high) {
            winner = d;
            high = score;
        }
    }
    return winner;
}
export function durationOK(candidate: number | undefined, target: number | undefined) { if (!candidate || !target || [210, 240].includes(target))
    return true; return Math.abs(candidate - target) <= Math.max(target < 90 ? 12 : 18, Math.round(target * (target < 90 ? .15 : .12))); }
export function compatible(d: LyricsDoc, q: NativeQuery) { if (d.aiGenerated || d.aiSynced || d.syncLevel.startsWith("ai-") || (!d.lines.length && !d.instrumental))
    return false; if (q.language && !languageCompatible(d.lines.map(l => l.text).join('\n'), q.language))
    return false; if (!timed(d) || !q.duration || [210, 240].includes(q.duration))
    return true; const last = Math.max(0, ...d.lines.map(l => l.startMs)) / 1000; return last === 0 || (last <= q.duration + (q.duration < 75 ? 6 : 10) && (q.duration < 60 || last >= Math.min(55, q.duration * .4))); }
export function fromRaw(raw: unknown, source: string): LyricsDoc | null { if (typeof raw !== 'string' || !raw.trim())
    return null; return parseNativeLrc(raw, source); }
export function parseLyricsPlus(payload: any): LyricsDoc | null {
    if (!Array.isArray(payload?.lyrics))
        return null;
    const plain = String(payload.type).toLowerCase() === 'none';
    const lines: LyricsLine[] = [];
    let hasTime = false;
    for (const [i, row] of payload.lyrics.entries()) {
        if (!row || typeof row !== 'object')
            continue;
        const start = time(row.time), dur = time(row.duration);
        const end = start !== undefined && dur ? start + dur : undefined;
        const main: any[] = [], back: any[] = [];
        if (!plain && Array.isArray(row.syllabus))
            for (const w of row.syllabus) {
                const s = time(w?.time), e = time(w?.end) ?? (s !== undefined && time(w?.duration) ? s + Number(w.duration) : undefined);
                if (typeof w?.text !== 'string' || !w.text.trim() || s === undefined || e === undefined || e <= s)
                    continue;
                (w.isBackground === true ? back : main).push({ text: w.text, startMs: s, endMs: e });
            }
        const add = (value: string, spans: any[], background = false) => { if (!value.trim())
            return; const at = background ? spans[0]?.startMs : start ?? spans[0]?.startMs; if (!plain && at !== undefined)
            hasTime = true; const l: LyricsLine = { text: value, startMs: at ?? 0, endMs: (!background ? end : undefined) ?? spans.at(-1)?.endMs ?? (at ?? 0), words: spans.length ? spans : undefined, isBackground: background, agent: text(row.element?.singer) || undefined, groupId: back.length ? `lyricsplus:${i}` : undefined, translation: background ? undefined : text(row.translation) || undefined, romanization: background ? undefined : text(row.transliteration) || undefined }; lines.push(l); };
        add(!back.length && text(row.text) ? text(row.text) : main.map(w => w.text).join('').trim(), main);
        if (back.length)
            add(back.map(w => w.text).join('').trim(), back, true);
    }
    if (!lines.length)
        return null;
    if (hasTime)
        lines.sort((a, b) => a.startMs - b.startMs);
    for (const [i, l] of lines.entries())
        if (l.endMs <= l.startMs)
            l.endMs = Math.max(l.startMs + 250, lines.slice(i + 1).find(n => n.startMs > l.startMs)?.startMs ?? l.startMs + 4000);
    const writers = payload.metadata?.songWriters ?? payload.metadata?.writers;
    return { providerId: hasTime ? 'youlyplus_synced' : 'youlyplus_plain', syncLevel: hasTime ? (lines.some(l => l.words?.length) ? 'word' : 'line') : 'plain', instrumental: false, aiGenerated: false, aiSynced: false, lines, credits: writers ? [`Written by: ${Array.isArray(writers) ? writers.join(', ') : writers}`] : undefined };
}
export function tokens(d: LyricsDoc | null) { return !d || !timed(d) ? [] : d.lines.map(l => ({ time: l.startMs / 1000, endTime: l.endMs / 1000, text: l.text, isBackground: l.isBackground, agent: l.agent, groupId: l.groupId, translation: l.translation, romanization: l.romanization, words: l.words?.map(w => ({ word: w.text, time: w.startMs / 1000, endTime: w.endMs / 1000 })) })); }
export function videoIdFor(...ids: unknown[]) { for (const id of ids) {
    if (typeof id !== 'string')
        continue;
    const s = id.replace(/^yt[:-]/, '');
    if (/^[\w-]{11}$/.test(s))
        return s;
    try {
        const u = new URL(id);
        if (['www.youtube.com', 'youtube.com', 'music.youtube.com', 'youtu.be'].includes(u.hostname)) {
            const v = u.hostname === 'youtu.be' ? u.pathname.slice(1) : u.searchParams.get('v');
            if (v && /^[\w-]{11}$/.test(v))
                return v;
        }
    }
    catch { }
} return undefined; }
