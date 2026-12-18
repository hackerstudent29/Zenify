import axios from "axios";
import { jiosaavnCatalog } from "./jiosaavn-catalog.service.js";

// Old web history and likes can have the raw Saavn song ID as the database key.
// Resolve a page of missing credits in one lookup. Never search by title or modify saved IDs.
const cache = new Map<string, { expires: number; value: ReturnType<typeof creditFor> | null }>();
const missing = (name: unknown) => !name || /^(?:unknown(?: artist)?|artist|various artists?)$/i.test(String(name).trim());

function creditFor(raw: any) {
  const song = jiosaavnCatalog.normalizeTrack(raw);
  if (!song || missing(song.primaryArtist.name)) return null;
  const artist = { ...song.primaryArtist, id: "saavn-artist-" + song.primaryArtist.id };
  const album = song.albumId ? {id: "saavn-album-" + song.albumId, title: song.albumTitle, coverUrl: song.coverUrl} : null;
  const artists = song.artists.filter(a => a.role === "primary").map(a => ({ ...a, id: "saavn-artist-" + a.id, isMain: true }));
  return { artist, artists, album, title: song.title };
}

function songKey(row: any) {
  if (!row?.id || !row.title || !missing(row.artist?.name || row.artistName) || row.isAlbum || row.isArtist) return "";
  const id = String(row.id);
  // History projections sometimes omit the provider and replace the original cover.
  if (!row.audioUrl && !row.duration && row.type !== "track") return "";
  if (row.provider && !["saavn","jiosaavn"].includes(row.provider)) return "";
  const key = String(row.providerId || id).replace(/^(?:(?:jio)?saavn-)+/, "");
  return /^[\w-]{8}$/.test(key) ? key : "";
}

const fields = ["items","sections","tracks","track","songs","results","topSongs","recentlyPlayed","data"];
export async function repairWebCredits(payload: any) {
  const ids = new Set<string>();
  function visit(value: any, apply = false): any {
    if (!value || typeof value !== "object") return value;
    if (Array.isArray(value)) {
      if (apply) return value.map(row => visit(row, true));
      value.forEach(row => visit(row));
      return value;
    }
    const key = songKey(value);
    if (key) {
      if (!apply) ids.add(key);
      const credit = cache.get(key)?.value;
      if (apply && credit && credit.title.trim().toLowerCase() === String(value.title).trim().toLowerCase()) {
        const album = credit.album;
        return { ...value, artist: credit.artist, artists: credit.artists, artistName: credit.artist.name, artistId: credit.artist.id,
          ...(!value.album?.id && !value.albumId && album ? {album, albumId: album.id} : {}) };
      }
    }
    let result = value;
    for (const field of fields) {
      if (!value[field] || typeof value[field] !== "object") continue;
      const child = visit(value[field], apply);
      if (apply && child !== value[field]) {
        if (result === value) result = {...value};
        result[field] = child;
      }
    }
    return result;
  }
  visit(payload);
  if (!ids.size) return payload;
  const pending = [...ids].filter(id => (cache.get(id)?.expires || 0) <= Date.now()).slice(0, 40);
  if (pending.length) {
    try {
      const {data} = await axios.get("https://www.jiosaavn.com/api.php", {
        params: { __call: "song.getDetails", pids: pending.join(","), _format: "json", _marker: "0", api_version: "4", ctx: "web6dot0" },
        timeout: 2500, maxContentLength: 1500000,
      });
      const songs = Array.isArray(data?.songs) ? data.songs : Object.values(data || {});
      for (const id of pending) {
        const raw = songs.find((s: any) => s?.id === id);
        const value = raw ? creditFor(raw) : null;
        cache.set(id, {value, expires: Date.now() + (value ? 3600000 : 60000)});
        if (cache.size > 1024) cache.delete(cache.keys().next().value!);
      }
    } catch { /* A slow provider must not break playback or library access. */ }
  }
  return visit(payload, true);
}
