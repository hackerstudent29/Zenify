import axios from 'axios';
import { getCacheVal, setCacheVal } from '../utils/cache';
import { songs } from './web-songs';

type Row = Record<string, any>;
const clean = (text: string = '') => String(text || '').replace(/&quot;/g, '"')
  .replace(/&#039;|&apos;/g, "'").replace(/&amp;/g, '&').trim();
const image = (row: Row) => String(row.image || '').replace(/(50|150)x(50|150)(?=\.)/, '500x500');
const date = (row: Row) => Date.parse(row.more_info?.release_date || row.release_date);
const rows = (value: unknown): Row[] => Array.isArray(value) ? value.filter(r => r?.id && r.title && r.image) : [];

async function request(method: string, languages: string) {
  if (process.env.WEB_SEARCH_SAAVN === 'off') return {};
  try {
    const { data } = await axios.get('https://www.jiosaavn.com/api.php', {
      params: { __call: method, _format: 'json', _marker: '0', api_version: '4', ctx: 'web6dot0', n: 80, p: 1 },
      headers: { Cookie: 'L=' + encodeURIComponent(languages) },
      timeout: 5500,
    });
    return data || {};
  } catch { return {}; }
}

function playlists(items: unknown) {
  return rows(items).filter(r => r.type === 'playlist' && /^\d{1,18}$/.test(r.id)).map(r => ({
    id: String(r.id), title: clean(r.title), image: image(r), by: clean(r.more_info?.firstname || 'JioSaavn'),
  }));
}

async function load(languages: string) {
  const [collection, home] = await Promise.all([
    request('content.getAlbums', languages), request('webapi.getLaunchData', languages),
  ]);
  const now = Date.now();
  const releases = [...new Map([...rows(home.new_albums), ...rows(collection.data)]
    .filter(r => date(r) <= now).map(r => [r.type + ':' + r.id, r])).values()]
    .sort((a,b) => date(b) - date(a));
  const albums = releases.filter(r => r.type === 'album' && /^\d{4,}$/.test(r.id)).map(r => ({
    id: 'saavn-album-' + r.id, title: clean(r.title), image: image(r),
    by: clean(r.more_info?.artistMap?.primary_artists?.map((a: Row) => a.name).join(', ') ||
      r.more_info?.music || r.subtitle || r.language || 'Album'),
  }));
  const tracks = songs(releases.filter(r => r.type === 'song')).filter(t => t.audioUrl).slice(0, 40);
  return { tracks, albums, charts: playlists(home.charts), playlists: playlists(home.top_playlists) };
}

type Feed = Awaited<ReturnType<typeof load>>;
const pending = new Map<string, Promise<Feed>>();
export async function newReleases(languages: string) {
  const key = 'web:new:v1:' + languages;
  const cached = await getCacheVal<Feed>(key);
  if (cached) return cached;
  const running = pending.get(key);
  if (running) return running;
  const task = load(languages).then(async feed => {
    if (feed.tracks.length) {
      await setCacheVal(key, feed, 900);
      await setCacheVal(key + ':backup', feed, 86400);
    } else {
      const backup = await getCacheVal<Feed>(key + ':backup');
      if (backup) return backup;
    }
    return feed;
  }).finally(() => pending.delete(key));
  pending.set(key, task);
  return task;
}