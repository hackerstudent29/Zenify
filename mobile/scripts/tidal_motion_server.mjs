// Node 20+. Set TIDAL_CLIENT_ID and TIDAL_CLIENT_SECRET on the server.
// Run: node scripts/tidal_motion_server.mjs (defaults to port 3000).
// Serve through HTTPS, then build Flutter with
// --dart-define=ZENIFY_TIDAL_MOTION_URL=https://YOUR_HOST/tidal-motion
import { createServer } from 'node:http';
import { pathToFileURL } from 'node:url';

const normalize = value => String(value ?? '').normalize('NFKC').toLowerCase()
  .replace(/[’']/g, '').replace(/[^\p{L}\p{N}\p{M}]+/gu, ' ').trim();
const singleSuffix = /\s+(?:-\s*single|\(single\))$/i;
const included = data => Array.isArray(data?.included) ? data.included : [];
const ids = (item, relation) => {
  const data = item?.relationships?.[relation]?.data;
  return (Array.isArray(data) ? data : data ? [data] : []).map(entry => entry.id);
};
const validId = id => typeof id === 'string' && /^[a-zA-Z0-9_-]{1,40}$/.test(id);

export function createTidalResolver({ clientId, clientSecret, country = 'US', fetcher = fetch }) {
  let access;
  let tokenRequest;

  async function oauth() {
    if (access && access.expires > Date.now()) return access.token;
    tokenRequest ??= (async () => {
      const response = await fetcher('https://auth.tidal.com/v1/oauth2/token', {
        method: 'POST', redirect: 'error', signal: AbortSignal.timeout(3500),
        headers: {
          Authorization: 'Basic ' + Buffer.from(`${clientId}:${clientSecret}`).toString('base64'),
          'Content-Type': 'application/x-www-form-urlencoded',
        },
        body: new URLSearchParams({ grant_type: 'client_credentials' }),
      });
      if (!response.ok) throw Error('TIDAL token unavailable');
      const data = await response.json();
      if (typeof data.access_token !== 'string' || !data.access_token) throw Error('Invalid TIDAL token');
      access = { token: data.access_token, expires: Date.now() + Math.max(0, (Number(data.expires_in) || 60) - 30) * 1000 };
      return access.token;
    })().finally(() => { tokenRequest = undefined; });
    return tokenRequest;
  }

  async function catalog(path, params) {
    const query = new URLSearchParams({ countryCode: country, ...params });
    const token = await oauth();
    const response = await fetcher(`https://openapi.tidal.com/v2/${path}?${query}`, {
      redirect: 'error', signal: AbortSignal.timeout(3500),
      headers: { Authorization: `Bearer ${token}`, Accept: 'application/vnd.api+json' },
    });
    if (response.status === 401 && access?.token === token) access = undefined;
    if (response.status === 404) return {};
    if (!response.ok) throw Error('TIDAL catalog unavailable');
    return response.json();
  }

  const search = (query, type) => catalog('searchResults', { 'filter[query]': query, include: type });
  const detail = (type, id, include) => validId(id) ? catalog(`${type}/${id}`, { include }) : {};

  function artwork(payload, relations) {
    const allowed = new Set(relations.flatMap(relation => ids(payload.data, relation)));
    for (const resource of included(payload)) {
      if (resource.type !== 'artworks' || !allowed.has(resource.id) || resource.attributes?.mediaType !== 'VIDEO') continue;
      for (const entry of resource.attributes.files ?? []) {
        if (!entry?.href) continue;
        try {
          const url = new URL(entry.href);
          if (url.protocol === 'https:' && url.hostname === 'resources.tidal.com' &&
              !url.username && !url.password && !url.port &&
              (entry.type === 'video/mp4' || entry.type === 'application/vnd.apple.mpegurl' || /\.(mp4|m3u8)$/i.test(url.pathname))) {
            return url.href;
          }
        } catch { /* Try the next artwork variant. */ }
      }
    }
    return null;
  }

  function matchingArtist(payload, expected) {
    const artistIds = ids(payload.data, 'artists');
    return included(payload).some(item => item.type === 'artists' && artistIds.includes(item.id) &&
      normalize(item.attributes?.name) === normalize(expected));
  }

  async function matchingRelease(title, artist, single) {
    const titleKey = value => normalize(single ? String(value ?? '').replace(singleSuffix, '') : value);
    const releaseTitle = single ? title.replace(singleSuffix, '') : title;
    const payload = await search(`${releaseTitle} ${artist}`, 'albums');
    const candidates = included(payload).filter(item => item.type === 'albums' &&
      titleKey(item.attributes?.title) === titleKey(title) &&
      (!single || item.attributes?.albumType === 'SINGLE' || item.attributes?.numberOfItems === 1)).slice(0, 3);
    for (const result of await Promise.all(candidates.map(item => detail('albums', item.id, 'artists,coverArt')))) {
      if (matchingArtist(result, artist)) {
        const clip = artwork(result, ['coverArt']);
        if (clip) return clip;
      }
    }
    return null;
  }

  return async ({ kind, title, artist, duration, single, album }) => {
    if (kind === 'artist') {
      const payload = await search(artist, 'artists');
      const candidates = included(payload).filter(item => item.type === 'artists' && normalize(item.attributes?.name) === normalize(artist));
      const exact = candidates.filter(item => item.attributes?.name === artist);
      const matches = exact.length ? exact : candidates;
      if (matches.length !== 1) return null;
      const result = await detail('artists', matches[0].id, 'bannerArt,profileArt');
      return artwork(result, ['bannerArt', 'profileArt']);
    }
    if (kind === 'release') return matchingRelease(title, artist, single);
    if (album) {
      const clip = await matchingRelease(album, artist, singleSuffix.test(album));
      if (clip) return clip;
    }

    const payload = await search(`${title} ${artist}`, 'tracks');
    const candidates = included(payload).filter(item => item.type === 'tracks' &&
      normalize(item.attributes?.title) === normalize(title) &&
      (!duration || (typeof item.attributes?.duration === 'string' &&
        Math.abs(duration - isoSeconds(item.attributes.duration)) <= 6))).slice(0, 3);
    for (const result of await Promise.all(candidates.map(item => detail('tracks', item.id, 'artists,albums.coverArt')))) {
      if (!matchingArtist(result, artist)) continue;
      const albumIds = ids(result.data, 'albums');
      for (const item of included(result)) {
        if (item.type !== 'albums' || !albumIds.includes(item.id)) continue;
        const clip = artwork({ data: item, included: result.included }, ['coverArt']);
        if (clip) return clip;
      }
    }
    return null;
  };
}

function isoSeconds(duration) {
  const match = /^PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+(?:\.\d+)?)S)?$/.exec(duration);
  return match ? Number(match[1] || 0) * 3600 + Number(match[2] || 0) * 60 + Number(match[3] || 0) : Infinity;
}

export function createMotionServer(resolve) {
  const cache = new Map();
  const pending = new Map();
  return createServer(async (req, res) => {
    function reply(status, payload) {
      res.writeHead(status, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
      res.end(JSON.stringify(payload));
    }
    try {
      const url = new URL(req.url, 'http://localhost');
      if (url.pathname !== '/tidal-motion' || req.method !== 'GET') return reply(404, {});
      const text = name => (url.searchParams.get(name) ?? '').trim();
      const input = {
        kind: text('kind'), title: text('title'), artist: text('artist'), album: text('album'),
        duration: Number(text('duration')), single: text('single') === 'true',
      };
      if (!['artist', 'release', 'track'].includes(input.kind) || !input.artist ||
          (input.kind !== 'artist' && !input.title) ||
          [input.artist, input.title, input.album].some(value => value.length > 180) ||
          !Number.isFinite(input.duration) || input.duration < 0) return reply(400, {});
      const key = JSON.stringify(input);
      const hit = cache.get(key);
      if (hit && hit.expires > Date.now()) return reply(200, { url: hit.url });
      if (!pending.has(key)) {
        if (pending.size >= 12) return reply(429, {});
        pending.set(key, resolve(input).then(url => {
          cache.delete(key);
          cache.set(key, { url, expires: Date.now() + (url ? 3_600_000 : 300_000) });
          if (cache.size > 500) cache.delete(cache.keys().next().value);
          return url;
        }).finally(() => pending.delete(key)));
      }
      return reply(200, { url: await pending.get(key) });
    } catch {
      return reply(502, { url: null });
    }
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const { TIDAL_CLIENT_ID, TIDAL_CLIENT_SECRET, TIDAL_COUNTRY_CODE = 'US', PORT = '3000' } = process.env;
  if (!TIDAL_CLIENT_ID || !TIDAL_CLIENT_SECRET || !/^[A-Z]{2}$/.test(TIDAL_COUNTRY_CODE)) {
    console.error('Set TIDAL_CLIENT_ID, TIDAL_CLIENT_SECRET and, optionally, TIDAL_COUNTRY_CODE.');
    process.exitCode = 1;
  } else {
    const resolve = createTidalResolver({ clientId: TIDAL_CLIENT_ID, clientSecret: TIDAL_CLIENT_SECRET, country: TIDAL_COUNTRY_CODE });
    createMotionServer(resolve).listen(Number(PORT), '0.0.0.0');
  }
}
