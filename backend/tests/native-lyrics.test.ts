import { test } from 'node:test';
import assert from 'node:assert/strict';
import { best, compatible, fromRaw, parseLyricsPlus, tier, tokens, languageHint } from '../src/lyrics/native-resolution';
import { providers } from '../src/lyrics/native-providers';
import { resolveNative } from '../src/lyrics/native-service';
const q = { title: 'Sample Song', artist: 'Sample Artist', duration: 120, videoId: 'abcdefghijk' };
const raw = '[00:01.00]Example first line\n[01:00.00]Example second line';
const metadata = { title: q.title, artist: q.artist, duration: q.duration };
const plus = { type: 'Word', metadata, lyrics: [{ time: 1000, duration: 2000, syllabus: [{ time: 1000, duration: 1000, text: 'Example ' }, { time: 2000, duration: 1000, text: 'first line' }], translation: 'Translated example' }, { time: 60000, duration: 2000, text: 'Example second line', syllabus: [{ time: 60000, duration: 2000, text: 'Example second line' }] }] };
test('LRC, enhanced LRC, ranges, plain', () => { assert.equal(fromRaw(raw, 'lrclib_synced')?.lines[1].startMs, 60000); assert.equal(fromRaw('[00:01.00]<00:01.00>One <00:02.00>two<00:03.00>', 'lrc_red')?.lines[0].words?.[1].endMs, 3000); assert.equal(fromRaw('00:00:01,000 --> 00:00:03,000\nExample', 'simpmusic')?.lines[0].endMs, 3000); const plain = fromRaw('A plain example', 'lrclib_plain')!; assert.equal(plain.syncLevel, 'plain'); assert.deepEqual(tokens(plain), []); });
test('native ranking, matching and translation', () => { const a = fromRaw(raw, 'lrclib_synced')!; const b = parseLyricsPlus(plus)!; assert.equal(tier(b), 4); assert.equal(best([a, b])?.providerId, 'youlyplus_synced'); assert.equal(best([a, b], '', 'lrclib')?.providerId, 'lrclib_synced'); assert.equal(best([{ ...b, aiGenerated: true }]), null); assert.equal(best([a, { ...b, aiSynced: true }])?.lines[0].translation, undefined); assert.equal(best([a, b], '', 'lrclib')?.lines[0].translation, 'Translated example'); assert.equal(compatible(a, { ...q, duration: 20 }), false); assert.equal(languageHint('தமிழ்', '', 'english'), 'tamil'); });
test('backing vocals retain grouping and timing', () => { const d = parseLyricsPlus({ lyrics: [{ time: 1000, duration: 2000, syllabus: [{ text: 'Main', time: 1000, duration: 2000 }, { text: 'Echo', time: 1500, duration: 1000, isBackground: true }] }] })!; assert.equal(d.lines.length, 2); assert.equal(d.lines[1].isBackground, true); assert.equal(d.lines[0].groupId, d.lines[1].groupId); assert.equal(tokens(d)[1].time, 1.5); });
test('all six provider adapters and shared cache (mock HTTP)', async () => { const real = global.fetch; let calls = 0; global.fetch = async (input, init) => { calls++; const u = String(input); let body: any = null; if (u.includes('lyricsplus.'))
    body = plus;
else if (u.includes('lrclib.net'))
    body = { trackName: q.title, artistName: q.artist, duration: 120, syncedLyrics: raw };
else if (u.includes('lrc.red/search'))
    body = { hits: [{ ...metadata, isrc: 'USABC1234567' }] };
else if (u.includes('lrc.red/s/'))
    return new Response(raw);
else if (u.includes('simpmusic.org'))
    body = { type: 'success', data: [{ durationSeconds: 120, syncedLyrics: raw }] };
else if (u.endsWith('/next'))
    body = { tabRenderer: { tabIdentifier: 'lyrics', endpoint: { browseEndpoint: { browseId: 'example' } } } };
else if (u.endsWith('/browse'))
    body = { musicDescriptionShelfRenderer: { description: { runs: [{ text: 'Example official lyrics' }] } } };
else if (u.endsWith('/get_transcript'))
    body = { rows: [{ transcriptCueRenderer: { startOffsetMs: 1000, cue: { simpleText: 'Example first line' } } }, { transcriptCueRenderer: { startOffsetMs: 60000, cue: { simpleText: 'Example second line' } } }] }; return body ? new Response(JSON.stringify(body)) : new Response('', { status: 404 }); }; try {
    for (const [id, fn] of Object.entries(providers)) {
        const doc = await fn(q, new AbortController().signal);
        assert.ok(doc, id);
    }
    const first = await resolveNative(q);
    assert.equal(first.doc?.providerId, 'youlyplus_synced');
    const before = calls;
    await resolveNative(q);
    assert.equal(calls, before);
    await resolveNative(q, { force: true });
    assert.ok(calls > before);
    const selected = await resolveNative({ ...q, preferredProvider: 'lrclib' });
    assert.equal(selected.doc?.providerId, 'lrclib_synced');
}
finally {
    global.fetch = real;
} });
test('progressive results and deduplication', async () => { const old = { ...providers }; let count = 0; try {
    for (const id of Object.keys(providers) as (keyof typeof providers)[])
        providers[id] = async () => { count++; await new Promise(r => setTimeout(r, id === 'lrclib' ? 50 : 650)); return id === 'lrclib' ? fromRaw(raw, 'lrclib_synced') : null; };
    const query = { ...q, title: 'Progressive test' };
    const partial = await resolveNative(query, { progress: true });
    assert.equal(partial.pending, true);
    assert.equal(partial.doc?.providerId, 'lrclib_synced');
    const final = await resolveNative(query);
    assert.equal(final.pending, false);
    assert.equal(final.doc?.providerId, 'lrclib_synced');
    assert.equal(count, 6);
}
finally {
    Object.assign(providers, old);
} });
