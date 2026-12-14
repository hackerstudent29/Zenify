import test from 'node:test';
import assert from 'node:assert/strict';
import { mergeCatalog, type Catalog } from '../src/services/web-search-rank';

const empty: Catalog = { tracks: [], artists: [], albums: [], playlists: [] };
test('ranks original releases across 100 multilingual search fixtures', () => {
  const titles = ['காற்று', 'வானம்', 'പ്രണയം', 'కలలు', 'बारिश', 'ರಾತ್ರಿ', 'ਚੰਨ', '東京', 'أغنية', 'River'];
  for (const title of titles)
    for (let i = 0; i < 10; i++) {
      const q = title + ' ' + i;
      const song = { id: 'original', title: q, artist: { name: 'Artist' }, duration: 180 };
      const { tracks } = mergeCatalog(q, [
        {
          ...empty,
          tracks: [
            { ...song, id: 'cover', title: q + ' (Cover)' },
            song,
            { ...song, id: 'single', title: q + ' (From "Film")', duration: 181 },
          ],
        },
      ]);
      assert.deepEqual(
        tracks.map((t) => t.id),
        ['original', 'cover'],
      );
    }
});
test('preserves distinct recordings, deduplicates ISRC and excludes duplicate IDs', () => {
  const song = { id: 'one', title: 'River', isrc: 'abc', duration: 181 };
  const result = mergeCatalog('river', [
    { ...empty, tracks: [song, song] },
    {
      ...empty,
      tracks: [
        { ...song, id: 'alias', title: 'River single' },
        { ...song, id: 'live', isrc: 'xyz', duration: 297 },
      ],
    },
  ]);
  assert.deepEqual(
    result.tracks.map((t) => t.id),
    ['one', 'live'],
  );
});
test('strong song credits distinguish an artist from a shorter name', () => {
  const result = mergeCatalog('anirudh', [
    {
      ...empty,
      artists: [
        { id: '1', name: 'Anirudh', imageUrl: 'a' },
        { id: '2', name: 'Anirudh Ravichander', imageUrl: 'b' },
      ],
      tracks: Array.from({ length: 8 }, (_, i) => ({ id: String(i), artistId: '2', title: 'Song ' + i })),
    },
  ]);
  assert.equal(result.artists[0].id, '2');
});
