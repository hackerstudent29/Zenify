import axios from "axios";
import type { FastifyInstance } from "fastify";

type Kind = "album" | "song";
type Query = { kind: Kind; title: string; artist: string; album: string; id: string };
type AppleItem = {
  trackId?: number; collectionId?: number; trackName?: string; collectionName?: string;
  artistName?: string; artworkUrl100?: string; wrapperType?: string; kind?: string;
};

const cache = new Map<string, { url: string | null; until: number }>();
const pending = new Map<string, Promise<string | null>>();
const waiting: Array<() => void> = [];
let active = 0;
const normalize = (s = "") => s.normalize("NFKC").toLowerCase().replace(/&amp;/g, "&")
  .replace(/[^\p{L}\p{M}\p{N}]+/gu, " ").trim();
const titleKey = (s = "") => normalize(s.replace(/\s*-\s*(single|ep)$/i, "")
  .replace(/\s*[\[(](?:original (?:motion picture )?soundtrack|original score)[\])]/ig, ""));
const baseSong = (s = "") => titleKey(s.replace(/\s*[\[(](?:from\s+|feat\.?\s+)[^)\]]*[\])]/ig, ""));
const credits = (s = "") => s.split(/,|&|\s+feat\.?\s+/i).map(v => normalize(v).replace(/ /g, "")).filter(Boolean);

// Only accept a release image. Never expose Apple playback, preview or page URLs.
export function matchArtwork(q: Query, rows: AppleItem[]): string | null {
  const artists = credits(q.artist);
  const title = titleKey(q.title);
  const album = titleKey(q.album);
  let best = 0;
  let url: string | null = null;
  let ambiguous = false;
  for (const row of rows) {
    const song = q.kind === "song";
    if (song ? row.kind !== "song" : row.wrapperType !== "collection") continue;
    const art = row.artworkUrl100;
    if (!art || !/^https:\/\/is\d+-ssl\.mzstatic\.com\/image\/thumb\/Music[^/]*\/.+\/\d+x\d+[^/]+$/i.test(art)) continue;
    const candidate = art.replace(/\/\d+x\d+[^/]+$/, "/800x800bb.jpg");
    if (q.id && String(song ? row.trackId : row.collectionId) === q.id) return candidate;
    const name = song ? row.trackName : row.collectionName;
    const exact = title && titleKey(name) === title;
    const sameAlbum = album && titleKey(row.collectionName) === album;
    const sameArtist = credits(row.artistName).some(a => artists.includes(a));
    if (!exact && !(song && baseSong(q.title) && baseSong(name) === baseSong(q.title) && (sameAlbum || sameArtist))) continue;
    if (artists.length && !sameArtist) continue;
    const score = (exact ? 4 : 1) + (sameArtist ? 3 : 0) + (sameAlbum ? 5 : 0);
    if (score > best) { best = score; url = candidate; ambiguous = false; }
    else if (score === best && url !== candidate && !sameAlbum && (!sameArtist || !exact)) ambiguous = true;
  }
  return ambiguous ? null : url;
}

export async function resolveArtwork(q: Query): Promise<string | null> {
  const key = JSON.stringify([q.kind, q.id, titleKey(q.title), normalize(q.artist), titleKey(q.album)]);
  const cached = cache.get(key);
  if (cached && cached.until > Date.now()) return cached.url;
  const existing = pending.get(key);
  if (existing) return existing;
  if (pending.size >= 96) return null;
  const job = (async () => {
    if (active >= 6) await new Promise<void>(resume => waiting.push(resume));
    else active++;
    try {
      const term = [q.kind === "song" ? baseSong(q.title) : titleKey(q.title), q.artist.split(/,|&/)[0]].join(" ").trim();
      const {data} = await axios.get(q.id ? "https://itunes.apple.com/lookup" : "https://itunes.apple.com/search", {
        params: q.id ? {id:q.id, country:"IN"} : {term, media:"music", entity:q.kind, country:"IN", limit:20},
        timeout:4500, maxContentLength:512*1024, maxRedirects:0,
      });
      const url = matchArtwork(q, Array.isArray(data?.results) ? data.results : []);
      cache.set(key, { url, until:Date.now() + (url ? 86400000 : 300000) });
      if (cache.size > 4096) cache.delete(cache.keys().next().value!);
      return url;
    } catch { return null; }
    finally {
      const next = waiting.shift();
      if (next) next(); else active--;
    }
  })();
  pending.set(key, job);
  try { return await job; } finally { pending.delete(key); }
}

export function registerArtwork(server: FastifyInstance) {
  server.get<{Querystring: Query & {size?: string}}>("/artwork", async (req, reply) => {
    const {kind, title, artist = "", album = "", id = ""} = req.query;
    if ((kind !== "album" && kind !== "song") || ![title, artist, album, id].every(v => typeof v === "string" && v.length <= 240)
        || !title.trim() || !/^\d{0,18}$/.test(id)) return reply.code(400).send({error:"Invalid artwork request"});
    const url = await resolveArtwork({kind,title,artist,album,id});
    if (url) {
      const size = req.query.size;
      const cover = size && ["128", "320", "512"].includes(size)
        ? url.replace("/800x800bb.jpg", "/" + size + "x" + size + "bb.jpg") : url;
      return reply.header("Cache-Control", "public, max-age=86400").redirect(cover);
    }
    return reply.header("Cache-Control","public, max-age=60").type("image/svg+xml").send(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100"><rect width="100" height="100" fill="#303034"/><path d="M67 20v49a11 9 0 1 1-5-8V36l-26 6v34a11 9 0 1 1-5-8V28z" fill="#97979e"/></svg>');
  });
}