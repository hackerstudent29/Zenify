import type { LyricsDoc, LyricsLine, LyricsWord } from './types';
// Direct port of mobile/lib/services/lyrics_service.dart:LrcParser.
const tag = /\[(\d{1,2}):(\d{2})(?:\.(\d{2,3}))?\]/g;
const range = /^\[(\d{1,2}):(\d{2})(?:\.(\d{2,3}))?\s*(?:[-–—]|->|,)\s*(\d{1,2}):(\d{2})(?:\.(\d{2,3}))?\]/;
const bare = /^(?:(\d{1,2}):)?(\d{1,2}):(\d{2})(?:[.,](\d{1,3}))?\s*(?:[-–—]|-->|->)\s*(?:(\d{1,2}):)?(\d{1,2}):(\d{2})(?:[.,](\d{1,3}))?(?:\s+(.*))?$/;
const word = /<(\d{1,2}):(\d{2})(?:\.(\d{2,3}))?>/g;
const ms = (m?: string, s?: string, f?: string, h?: string) => Number(h || 0) * 3600000 + Number(m || 0) * 60000 + Number(s || 0) * 1000 + Number((f || '0').padEnd(3, '0'));
function spans(line: string): LyricsWord[] | undefined { const tags = [...line.matchAll(word)]; const words: LyricsWord[] = []; for (const [i, m] of tags.entries()) {
    const startMs = ms(m[1], m[2], m[3]);
    const next = tags[i + 1];
    const t = line.slice(m.index! + m[0].length, next?.index ?? line.length).trim();
    if (!t)
        continue;
    const n = next ? ms(next[1], next[2], next[3]) : 0;
    const endMs = n > startMs ? n : startMs + 320;
    const parts = t.split(/\s+/);
    if (parts.length === 1) {
        words.push({ text: t, startMs, endMs });
        continue;
    }
    const chars = parts.reduce((s, p) => s + p.length, 0);
    let at = startMs;
    for (const p of parts) {
        const end = at + Math.max(60, Math.round(p.length / Math.max(1, chars) * (endMs - startMs)));
        words.push({ text: p, startMs: at, endMs: end });
        at = end;
    }
} return words.length ? words : undefined; }
export function parseNativeLrc(raw: string, providerId: string): LyricsDoc | null {
    const rows = raw.split(/\r?\n/);
    const timed: {
        startMs: number;
        end?: number;
        text: string;
        words?: LyricsWord[];
    }[] = [];
    const plain: string[] = [];
    const add = (startMs: number, t: string, end?: number) => { const words = spans(t); const text = t.replace(word, '').replace(/\s+/g, ' ').trim() || '• • •'; timed.push({ startMs, text, end: end !== undefined && end > startMs ? end : undefined, words }); };
    for (let i = 0; i < rows.length; i++) {
        const l = rows[i].trim();
        if (!l || l === 'WEBVTT' || (/^\d+$/.test(l) && bare.test(rows[i + 1]?.trim() || '')) || (/^\[\D/.test(l)))
            continue;
        const r = l.match(range);
        if (r) {
            add(ms(r[1], r[2], r[3]), l.slice(r[0].length).replace(tag, ''), ms(r[4], r[5], r[6]));
            continue;
        }
        const b = l.match(bare);
        if (b) {
            let t = b[9] || '';
            if (!t) {
                while (i + 1 < rows.length && rows[i + 1].trim() && !bare.test(rows[i + 1].trim())) {
                    if (/^\d+$/.test(rows[i + 1].trim()) && bare.test(rows[i + 2]?.trim() || ''))
                        break;
                    t += ' ' + rows[++i].trim();
                }
            }
            add(ms(b[2], b[3], b[4], b[1]), t, ms(b[6], b[7], b[8], b[5]));
            continue;
        }
        const stamps = [...l.matchAll(tag)];
        if (stamps.length) {
            let end: number | undefined;
            const last = stamps.at(-1)!;
            if (stamps.length >= 2 && !l.slice(last.index! + last[0].length).trim()) {
                const prev = stamps.at(-2)!;
                if (l.slice(prev.index! + prev[0].length, last.index).replace(word, '').trim()) {
                    end = ms(last[1], last[2], last[3]);
                    stamps.pop();
                }
            }
            for (const m of stamps)
                add(ms(m[1], m[2], m[3]), l.replace(tag, ''), end);
        }
        else
            plain.push(l);
    }
    const lines: LyricsLine[] = timed.length ? timed.sort((a, b) => a.startMs - b.startMs).map((l, i, a) => ({ startMs: l.startMs, endMs: l.end ?? (l.words?.length ? Math.max(l.words.at(-1)!.endMs, l.startMs + 500) : ((a[i + 1]?.startMs || 0) > l.startMs ? a[i + 1].startMs : l.startMs + 3500)), text: l.text, words: l.words })) : plain.map(text => ({ startMs: 0, endMs: 0, text }));
    if (!lines.length)
        return null;
    return { providerId, syncLevel: timed.length ? (lines.some(l => l.words?.length) ? 'word' : 'line') : 'plain', instrumental: false, aiGenerated: false, aiSynced: false, lines };
}
