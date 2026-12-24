import assert from 'node:assert/strict';
import { once } from 'node:events';
import test from 'node:test';
import { createMotionServer, createTidalResolver } from '../scripts/tidal_motion_server.mjs';

const link = 'https://resources.tidal.com/videos/test.mp4';
const id = (type, id) => ({ type, id });
const artist = { ...id('artists', 'artist1'), attributes: { name: 'Test Artist' } };
const wrong = { ...id('artists', 'wrong1'), attributes: { name: 'Other Artist' } };
const art = { ...id('artworks', 'art1'), attributes: { mediaType: 'VIDEO', files: [{ href: link, type: 'video/mp4' }] } };
const album = { ...id('albums','album1'), attributes: { title: 'Test Release', albumType: 'SINGLE', numberOfItems: 1 }, relationships: {
  artists: { data: [id('artists','artist1')] }, coverArt: { data: [id('artworks','art1')] },
} };
const wrongAlbum = { ...album, id: 'wrongAlbum', relationships: { ...album.relationships, artists: { data: [id('artists','wrong1')] } } };
const track = { ...id('tracks','track1'), attributes: { title: 'Test Song', duration: 'PT3M10S' }, relationships: {
  artists: { data: [id('artists','artist1')] }, albums: { data: [id('albums','album1')] },
} };

test('official resolver handles artist hero, album, single, and unidentified track release', async () => {
  let oauthCalls = 0;
  const json = body => Response.json(body);
  const fetcher = async (value, init) => {
    const url = new URL(value);
    if (url.hostname === 'auth.tidal.com') {
      oauthCalls++;
      assert.match(init.headers.Authorization, /^Basic /);
      return json({ access_token: 'fixture', expires_in: 1200 });
    }
    assert.equal(url.hostname, 'openapi.tidal.com');
    assert.equal(init.headers.Authorization, 'Bearer fixture');
    switch (url.pathname) {
      case '/v2/searchResults': {
        const entries = { albums: [wrongAlbum, album], artists: [artist], tracks: [track] };
        return json({ included: entries[url.searchParams.get('include')] });
      }
      case '/v2/albums/album1': return json({ data: album, included: [artist, art] });
      case '/v2/albums/wrongAlbum': return json({ data: wrongAlbum, included: [wrong, art] });
      case '/v2/tracks/track1': return json({ data: track, included: [artist, album, art] });
      case '/v2/artists/artist1': return json({ data: { ...artist, relationships: { bannerArt: { data: [id('artworks','art1')] } } }, included: [art] });
      default: return new Response(null, { status: 404 });
    }
  };
  const resolve = createTidalResolver({ clientId: 'fixture-id', clientSecret: 'fixture-secret', fetcher });
  assert.equal(await resolve({ kind: 'artist', artist: 'Test Artist' }), link);
  assert.equal(await resolve({ kind: 'release', title: 'Test Release', artist: 'Test Artist' }), link);
  assert.equal(await resolve({ kind: 'release', title: 'Test Release', artist: 'Test Artist', single: true }), link);
  assert.equal(await resolve({ kind: 'release', title: 'Test Release - Single', artist: 'Test Artist', single: true }), link);
  assert.equal(await resolve({ kind: 'track', title: 'Test Song', artist: 'Test Artist', album: 'Missing Album', duration: 190 }), link);
  assert.equal(await resolve({ kind: 'track', title: 'Test Song', artist: 'Test Artist', duration: 190 }), link);
  assert.equal(await resolve({ kind: 'track', title: 'Test Song', artist: 'Test Artist', duration: 250 }), null);
  assert.equal(await resolve({ kind: 'release', title: 'Test Release', artist: 'Wrong Artist' }), null);
  assert.equal(oauthCalls, 1);
});

test('public handler caches hits and rejects incomplete requests', async () => {
  let lookups = 0;
  const server = createMotionServer(async () => { lookups++; return link; });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  try {
    const base = `http://127.0.0.1:${server.address().port}/tidal-motion`;
    assert.equal((await fetch(`${base}?kind=artist`)).status, 400);
    for (let i = 0; i < 2; i++) {
      const r = await fetch(`${base}?kind=artist&artist=Test+Artist`);
      assert.deepEqual(await r.json(), { url: link });
    }
    assert.equal(lookups, 1);
  } finally {
    server.close();
    await once(server, 'close');
  }
});
