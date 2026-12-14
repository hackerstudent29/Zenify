import { newReleases } from './web-new';
import type { FastifyInstance } from 'fastify';
import axios from 'axios';
import { z } from 'zod';
import { prisma } from '../utils/prisma';
import { getCacheVal, setCacheVal } from '../utils/cache';
import { songs } from './web-songs';
import { ITunesCatalogProvider } from '../services/catalog-provider.service';
import { transliterateLineRuleBased } from '../utils/indic-transliterator';
import { mergeCatalog, type Catalog } from '../services/web-search-rank';

const globalCatalog = new ITunesCatalogProvider();
const pending = new Map<string, Promise<Catalog>>();
let cooldown = 0;
type Raw = Record<string, any>;
const clean = (s: string = '') =>
  String(s || '')
    .replace(/&quot;/g, '"')
    .replace(/&#039;|&apos;/g, "'")
    .replace(/&amp;/g, '&')
    .trim();
const art = (s: string = '') => (!s || s.includes('/_i/') ? '' : s.replace(/(50|150)x(50|150)(?=\.)/, '500x500'));

async function saavn(method: string, params: Raw) {
  if (Date.now() < cooldown || process.env.WEB_SEARCH_SAAVN === 'off') return [];
  try {
    const { data, status } = await axios.get('https://www.jiosaavn.com/api.php', {
      params: { __call: method, _format: 'json', _marker: '0', api_version: '4', ctx: 'web6dot0', ...params },
      timeout: 2800,
      signal: AbortSignal.timeout(3000),
      validateStatus: () => true,
    });
    if (status === 429 || status === 403) cooldown = Date.now() + 60_000;
    const items = data?.results ?? data?.list;
    return Array.isArray(items) ? (items as Raw[]) : [];
  } catch {
    return [];
  }
}
async function external(q: string): Promise<Catalog> {
  const search = (type: string, n: number) => saavn('search.get' + type + 'Results', { q, p: 1, n });
  const [tracks, artists, albums, playlists] = await Promise.all([
    search('', 30),
    search('Artist', 16),
    search('Album', 16),
    search('Playlist', 12),
  ]);
  return {
    tracks: songs(tracks),
    artists: artists
      .filter((a) => a.id && a.name)
      .map((a) => ({ id: 'saavn-artist-' + a.id, name: clean(a.name), imageUrl: art(a.image) })),
    albums: albums
      .filter((a) => a.id && a.title)
      .map((a) => ({
        id: 'saavn-album-' + a.id,
        title: clean(a.title),
        coverUrl: art(a.image),
        artist: { name: clean(a.subtitle || a.more_info?.music) },
      })),
    playlists: playlists
      .filter((p) => /^\d+$/.test(p.id) && p.title)
      .map((p) => ({
        id: 'saavn-playlist-' + p.id,
        name: clean(p.title),
        coverUrl: art(p.image),
        user: { name: clean(p.more_info?.firstname || p.subtitle || 'JioSaavn') },
      })),
  };
}
async function local(q: string): Promise<Catalog> {
  const match = { contains: q, mode: 'insensitive' as const };
  const artist = { select: { id: true, name: true, imageUrl: true } };
  const [tracks, artists, albums, playlists] = await Promise.all([
    prisma.track.findMany({
      where: {
        deletedAt: null,
        isUnlisted: false,
        releaseStatus: 'PUBLISHED',
        OR: [
          { title: match },
          { artist: { name: match } },
          { album: { title: match } },
          { featuredArtists: match },
        ],
      },
      select: {
        id: true,
        title: true,
        coverUrl: true,
        artistId: true,
        artist,
        albumId: true,
        album: { select: { title: true, id: true, coverUrl: true } },
        audioUrl: true,
        duration: true,
        language: true,
        isrc: true,
      },
      orderBy: { streams: 'desc' },
      take: 30,
    }),
    prisma.artist.findMany({ where: { name: match }, select: artist.select, take: 16 }),
    prisma.album.findMany({
      where: { title: match },
      select: { id: true, title: true, coverUrl: true, artist },
      take: 16,
    }),
    prisma.playlist.findMany({
      where: { isPublic: true, name: match },
      select: { id: true, name: true, coverUrl: true, user: { select: { name: true } } },
      take: 12,
    }),
  ]);
  return { tracks, artists, albums, playlists };
}
async function load(q: string, country: string, playlist?: string): Promise<Catalog> {
  if (playlist)
    return {
      tracks: songs(await saavn('playlist.getDetails', { listid: playlist, n: 50, p: 1 })),
      artists: [],
      albums: [],
      playlists: [],
    };
  const latin = /[\u0900-\u0dff]/.test(q) ? transliterateLineRuleBased(q).trim() : q;
  const [db, remote] = await Promise.all([bounded(local(q), 1500), external(q)]);
  const sources: Catalog[] = db ? [db, remote] : [remote];
  if ((remote.tracks.length < 5 || country !== 'in' || latin !== q) && globalCatalog.isAvailable()) {
    const result = await bounded(globalCatalog.search(latin || q, country, 20), 3200);
    if (result) sources.push({ ...result, playlists: [] });
  }
  return mergeCatalog(q, sources);
}
async function bounded<T>(job: Promise<T>, ms: number): Promise<T | null> {
  let timer: ReturnType<typeof setTimeout>;
  try {
    return await Promise.race([
      job,
      new Promise<null>((resolve) => {
        timer = setTimeout(() => resolve(null), ms);
      }),
    ]);
  } catch {
    return null;
  } finally {
    clearTimeout(timer);
  }
}
const schema = z.object({
  q: z.string().trim().min(1).max(120),
  country: z
    .string()
    .regex(/^[a-z]{2}$/)
    .default('in'),
  playlist: z
    .string()
    .regex(/^\d{1,18}$/)
    .optional(),
});

// Isolated from Android's provider selection. Only public catalog data is cached here.
export function registerWebSearch(server: FastifyInstance) {
  const releaseQuery = z.object({
    languages: z.string().regex(/^[a-z]{2,20}(,[a-z]{2,20}){0,4}$/).default('tamil,hindi,english'),
  });
  server.get('/web/new', { schema: { querystring: releaseQuery } }, async (req, reply) => {
    const feed = await newReleases(releaseQuery.parse(req.query).languages);
    if (!feed.tracks.length && !feed.albums.length) return reply.code(503).send({ error: 'Releases unavailable' });
    return feed;
  });
  server.get('/web', { schema: { querystring: schema } }, async (req, reply) => {
    const { q, country, playlist } = schema.parse(req.query);
    const key = 'web-search:v1:' + country + ':' + (playlist ? 'playlist:' + playlist : 'q:' + q.toLowerCase());
    const cached = await getCacheVal<Catalog>(key);
    if (cached) return cached;
    let task = pending.get(key);
    if (!task) {
      task = load(q, country, playlist)
        .then(async (data) => {
          if (Object.values(data).some((rows) => rows.length)) await setCacheVal(key, data, 300);
          return data;
        })
        .finally(() => pending.delete(key));
      pending.set(key, task);
    }
    const result = await task;
    if (playlist && !result.tracks.length) return reply.code(503).send({ error: 'Playlist unavailable' });
    return result;
  });
}
